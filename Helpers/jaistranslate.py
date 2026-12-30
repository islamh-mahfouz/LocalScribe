#!/usr/bin/env python3
"""Local Arabic-to-English translation with a private Metal worker."""

import argparse
import fcntl
import http.client
import json
import os
import re
import signal
import socket
import subprocess as sp
import sys
import time
from pathlib import Path

home = Path.home()
root = home / ".local/share/localscribe/jaistranslate"
model = root / "Jais-3-7B-Q4_K_M.gguf"
engine = root / "runtime/llama-server"
sock = root / "translate.sock"
track = root / "pid"
os.umask(0o077)


class Private(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(str(sock))


def request(path, data=None, timeout=100):
    c = Private("localhost", timeout=timeout)
    try:
        c.request(
            "GET" if data is None else "POST",
            path,
            body=None if data is None else json.dumps(data).encode(),
            headers={"Content-Type": "application/json"},
        )
        r = c.getresponse()
        body = r.read()
        if r.status != 200:
            raise RuntimeError(f"Local engine returned HTTP {r.status}")
        return json.loads(body)
    finally:
        c.close()


def running():
    if not track.exists():
        return None
    try:
        pid = int(track.read_text())
        cmd = sp.check_output(
            ["/bin/ps", "-ww", "-p", str(pid), "-o", "command="],
            text=True,
            stderr=sp.DEVNULL,
        )
        if cmd.strip().startswith(str(engine) + " ") and str(sock) in cmd:
            return pid
    except (ValueError, OSError, sp.SubprocessError):
        pass
    return None


def ready():
    if len(os.fsencode(sock)) >= 104:
        raise RuntimeError("Home path too long for the local socket")
    if not model.is_file() or model.stat().st_size != 5592226016:
        raise RuntimeError("Jais 3 7B model not ready")
    pid = running()
    proc = None
    if not pid:
        sock.unlink(missing_ok=True)
        cmd = [
            str(engine),
            "-m",
            str(model),
            "-a",
            "jais-3-7b",
            "--host",
            str(sock),
            "--offline",
            "--no-ui",
            "--no-slots",
            "-ngl",
            "99",
            "--device",
            "MTL0",
            "--parallel",
            "1",
            "--ctx-size",
            "8192",
            "--cache-ram",
            "0",
            "--no-cache-prompt",
            "--no-context-shift",
            "--sleep-idle-seconds",
            "300",
            "--no-warmup",
            "--poll",
            "0",
            "--threads",
            "4",
            "--jinja",
            "--log-disable",
        ]
        proc = sp.Popen(
            cmd,
            cwd=root,
            stdin=sp.DEVNULL,
            stdout=sp.DEVNULL,
            stderr=sp.DEVNULL,
            start_new_session=True,
            env={
                "HOME": str(home),
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "TMPDIR": os.environ.get("TMPDIR", str(root)),
                "LC_ALL": "en_US.UTF-8",
            },
        )
        track.write_text(str(proc.pid))
        pid = proc.pid
    until = time.monotonic() + 70
    while time.monotonic() < until:
        if proc and proc.poll() is not None:
            raise RuntimeError(
                f"Metal runtime failed to start (exit {proc.returncode})"
            )
        try:
            if request("/health", timeout=1).get("status") == "ok":
                return pid
        except (OSError, ValueError, RuntimeError, http.client.HTTPException):
            pass
        time.sleep(0.055)
    raise RuntimeError("Timed out waiting for the local translation model")


def times(text):
    hours = {
        "واحدة": 1,
        "واحده": 1,
        "اتنين": 2,
        "إتنين": 2,
        "تلاتة": 3,
        "تلاته": 3,
        "أربعة": 4,
        "اربعة": 4,
        "أربعه": 4,
        "اربعه": 4,
        "خمسة": 5,
        "خمسه": 5,
        "ستة": 6,
        "سته": 6,
        "سبعة": 7,
        "سبعه": 7,
        "تمانية": 8,
        "تمانيه": 8,
        "تسعة": 9,
        "تسعه": 9,
        "عشرة": 10,
        "عشره": 10,
        "حداشر": 11,
        "حداشَر": 11,
        "اتناشر": 12,
        "إتناشر": 12,
    }
    numbers = "|".join(map(re.escape, hours))
    expr = re.compile(
        r"(?<!\w)([لب]?)((?:"
        + numbers
        + r")|(?:1[012]|[1-9]))\s+([إا]لا\s+ربع|و\s*نص|و\s*ربع)(?!\w)"
    )

    def replace(m):
        n = hours.get(m[2])
        n = int(m[2]) if n is None else n
        if m[3].startswith(("إ", "ا")):
            clock = str((n - 2) % 12 + 1) + ":45"
        else:
            clock = str(n) + (":30" if m[3].endswith("نص") else ":15")
        return ("إلى " if m[1] == "ل" else m[1]) + clock

    parts = re.split(r"([.!?؟؛\n])", text)
    for i, clause in enumerate(parts):
        if re.search(
            r"(?:الساعة|الساعه|الاجتماع|اجتماع|المكالمة|الموعد|المعاد|الميعاد|الصبح|بالليل|مساء|الضهر|العصر)",
            clause,
        ):

            def safe(m, clause=clause):
                after = clause[m.end() :].lstrip()
                if re.match(
                    r"(?:جنيه|دولار|ساعات|ساعة|متر|كيلو|مليون|درجة|يوم|دقايق|بالمية|في المية|%)",
                    after,
                ):
                    return m[0]
                return replace(m)

            parts[i] = expr.sub(safe, clause)
    return "".join(parts)


def normalize(t):
    pairs = {
        "كوتزيلا": "Codezilla",
        "كودزيلا": "Codezilla",
        "كود زيلا": "Codezilla",
        "بايثون": "Python",
        "بايثن": "Python",
        "إن إت إن": "n8n",
        "إن إيت إن": "n8n",
        "ان ات ان": "n8n",
        "أوتوميشن": "automation",
        "اوتوميشن": "automation",
        "الجيميل": "Gmail",
        "جيميل": "Gmail",
        "درافت": "draft",
        "هرميز": "Hermes",
        "هيرميز": "Hermes",
        "الترانسكريبشن": "transcription",
        "الاكيريسي": "accuracy",
        "الأكيرسي": "accuracy",
        "كبيبيلتيز": "capabilities",
    }
    for key in sorted(pairs, key=len, reverse=True):
        t = re.sub(
            r"(?<!\w)(و?)" + re.escape(key) + r"(?!\w)",
            lambda m, key=key: ("و " if m[1] else "") + pairs[key],
            t,
        )
    return times(t)


def translate(t, effort):
    prompt = (
        "Translate this Egyptian Arabic into natural English. Preserve the exact meaning, including who does what, negations, times, numbers, and filenames. Return only the English translation.\n\n"
        + t
    )
    obj = {
        "model": "jais-3-7b",
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0 if effort == "low" else 0.7,
        "top_p": 0.95,
        "top_k": 20,
        "repeat_penalty": 1,
        "presence_penalty": 0,
        "seed": 42,
        "max_tokens": 1024 if effort == "low" else 4096,
        "cache_prompt": False,
        "stream": False,
        "chat_template_kwargs": {"reasoning_effort": effort},
    }
    r = request("/v1/chat/completions", obj, timeout=155)
    choice = r["choices"][0]
    result = (choice["message"].get("content") or "").strip()
    if choice.get("finish_reason") != "stop" or not result:
        raise RuntimeError(
            "Incomplete translation; split into shorter sections or use low effort"
        )
    if any(tok in result for tok in ("<ifm|", "<|ifm|", "<think>", "</think>")):
        raise RuntimeError("Unexpected formatting in model output")
    return result, r


def work():
    p = argparse.ArgumentParser(
        description="Jais 3 7B • Translate Arabic to English on this Mac. Input from stdin, --audio, or --file. No requests leave this Mac."
    )
    g = p.add_mutually_exclusive_group()
    g.add_argument("--audio", type=Path)
    g.add_argument("--file", type=Path)
    g.add_argument(
        "--stop", action="store_true", help="release model and stop private worker now"
    )
    g.add_argument("--status", action="store_true")
    p.add_argument(
        "--raw", action="store_true", help="skip vocabulary and spoken time formatting"
    )
    p.add_argument("--stats", action="store_true", help="report timings on stderr")
    p.add_argument(
        "--effort",
        choices=["low", "high"],
        default="low",
        help="low for speed, high for an additional reasoning pass",
    )
    a = p.parse_args()
    if a.status or a.stop:
        pid = running()
        if a.stop and pid:
            os.kill(pid, signal.SIGTERM)
            for i in range(120):
                if not running():
                    break
                time.sleep(0.05)
            if running():
                raise RuntimeError("Worker is still shutting down")
            track.unlink(missing_ok=True)
            sock.unlink(missing_ok=True)
            pid = None
        if pid:
            info = request("/props", timeout=3)
            print(
                "Jais 3 7B •",
                "asleep" if info.get("is_sleeping") else "ready",
                "• PID",
                pid,
                "• private Mac socket",
            )
        else:
            print("Jais 3 7B • stopped")
        return
    start = time.monotonic()
    if a.audio:
        t = sp.check_output(
            [
                "/usr/bin/python3",
                str(Path(__file__).with_name("tinyasr.py")),
                "-l",
                "ar",
                str(a.audio.expanduser().resolve()),
            ],
            text=True,
            timeout=240,
            env=dict(
                os.environ,
                PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
                PYTHONUTF8="1",
            ),
        )
    elif a.file:
        t = a.file.expanduser().read_text(encoding="utf-8")
    else:
        if sys.stdin.isatty():
            print("Enter Arabic, then press Return and Ctrl-D:", file=sys.stderr)
        t = sys.stdin.read()
    t = t.strip()
    if not t:
        raise RuntimeError("No text to translate")
    if len(t) > 3000:
        raise RuntimeError(
            "Please split into shorter sections (maximum 3000 characters)."
        )
    if not a.raw:
        t = normalize(t)
    if any(x in t for x in ("<|ifm|", "<ifm|", "<bos>", "<eos>", "<start_of_image>")):
        raise RuntimeError("Unsupported control sequence in source")
    pre = time.monotonic()
    pid = ready()
    warm = time.monotonic()
    result, r = translate(t, a.effort)
    end = time.monotonic()
    if not re.search(r"[A-Za-z]", result) or len(re.findall(r"[ء-ي]", result)) > len(
        re.findall(r"[A-Za-z]", result)
    ):
        raise RuntimeError(
            "Jais did not return an English translation. Review the Arabic source."
        )
    if not a.raw:

        def clocks(s):
            return re.findall(r"(?<![0-9])0?([1-9]|1[0-2]):([0-5][0-9])(?![0-9])", s)

        if clocks(t) and clocks(result) != clocks(t):
            raise RuntimeError(
                "Time changed or was omitted. Check the original before using this translation."
            )
    if a.stats:
        print(
            json.dumps(
                {
                    "preprocess": round(pre - start, 4),
                    "startup": round(warm - pre, 4),
                    "translation": round(end - warm, 4),
                    "total": round(end - start, 4),
                    "pid": pid,
                    "usage": r.get("usage"),
                    "timings": r.get("timings"),
                }
            ),
            file=sys.stderr,
        )
    print(result)


if __name__ == "__main__":
    try:
        if not root.is_dir():
            sys.exit("Translation is optional. Run make translation first.")
        with (root / "worker.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            work()
    except (
        OSError,
        RuntimeError,
        ValueError,
        sp.SubprocessError,
        http.client.HTTPException,
    ) as ex:
        sys.exit(str(ex))
