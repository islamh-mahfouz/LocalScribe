#!/usr/bin/env python3
"""Decode local media and stream 16 kHz PCM to the TinyASR C API."""

import argparse
import ctypes as C
import json
import os
import subprocess
import sys
from pathlib import Path

root = Path.home() / ".local/share/localscribe/tinyasr"
models = root / "models"
p = argparse.ArgumentParser(
    description="Offline TinyASR transcription. Detects one language per recording (Arabic or English)."
)
p.add_argument("file", type=Path, help="local audio or video file")
p.add_argument("-l", "--language", choices=["auto", "ar", "en"], default="auto")
p.add_argument("--json", action="store_true", help="include word timestamps in seconds")
p.add_argument(
    "-o", "--output", type=Path, help="write a new UTF-8 file instead of stdout"
)
a = p.parse_args()
if not a.file.is_file():
    p.error("input must be a local file")
if a.output and a.output.exists():
    p.error("output already exists")
lib = C.CDLL(
    str(root / ("libtinyasr.dylib" if sys.platform == "darwin" else "libtinyasr.so"))
)
P, S, N, I = C.c_void_p, C.c_char_p, C.c_size_t, C.c_int32


def bind(name, result, *params):
    f = getattr(lib, name)
    f.restype, f.argtypes = result, params
    return f


def detect(pcm):
    data = (models / "tinylid.bin").read_bytes()
    vad = (models / "silero_vad.onnx").read_bytes()
    lid = bind("tinylid_load", P, S, N)(data, len(data))
    if not lid or bind("tinylid_set_vad", I, P, S, N)(lid, vad, len(vad)) != 0:
        sys.exit("Cannot load language detector")
    code = C.create_string_buffer(32)
    status = bind("tinylid_detect", I, P, P, N, S, P, N, P)(
        lid, pcm, len(pcm) // 4, b"ar,en", code, 32, None
    )
    bind("tinylid_free", None, P)(lid)
    if status != 1:
        sys.exit(
            "No speech detected in the first minute. Select -l ar or -l en for long intros."
        )
    return code.value.decode()


def transcribe(audio):
    first = audio.read(64000 * (60 if a.language == "auto" else 1))
    if not first:
        sys.exit("No decodable audio")
    lang = detect(first) if a.language == "auto" else a.language
    err = C.create_string_buffer(1024)

    def path(name):
        return os.fsencode(models / name)

    m = bind("tinyasr_load_file", P, S, S, P, N)(
        path("ar.tzf" if lang == "ar" else "en-ru-uk.tzf"),
        path("silero_vad.onnx"),
        err,
        len(err),
    )
    if not m or not bind("tinyasr_set_para_file", I, P, S, P, N)(
        m, path("tinypar.tpar"), err, len(err)
    ):
        sys.exit(err.value.decode())
    bind("tinyasr_set_threads", None, P, C.c_uint32)(
        m, 4 if sys.platform == "darwin" else 2
    )
    rec = bind("tinyasr_file_new", P, P, S, C.c_uint32, P, N)(
        m, lang.encode(), 4, err, len(err)
    )
    if not rec:
        sys.exit(err.value.decode())
    push = bind("tinyasr_file_push", None, P, P, N)
    take = bind("tinyasr_file_next", S, P)
    words = []

    def drain():
        while True:
            part = take(rec)
            if not part:
                break
            words.extend(json.loads(part))

    chunk = first
    while chunk:
        push(rec, chunk, len(chunk) // 4)
        drain()
        chunk = audio.read(64000)
    bind("tinyasr_file_finish", None, P)(rec)
    drain()
    bind("tinyasr_file_free", None, P)(rec)
    bind("tinyasr_free", None, P)(m)
    text = "".join(
        ("" if w.get("join") or i == 0 or words[i - 1]["text"].endswith("\n") else " ")
        + w["text"]
        for i, w in enumerate(words)
    ).strip()
    if not text:
        sys.exit("No speech recognized")
    return (
        json.dumps({"language": lang, "text": text, "words": words}, ensure_ascii=False)
        if a.json
        else text
    )


cmd = [
    "ffmpeg",
    "-nostdin",
    "-v",
    "error",
    "-xerror",
    "-protocol_whitelist",
    "file,pipe",
    "-i",
    str(a.file.resolve()),
    "-map",
    "0:a:0",
    "-ac",
    "1",
    "-ar",
    "16000",
    "-f",
    "f32le",
    "pipe:1",
]
with subprocess.Popen(cmd, stdout=subprocess.PIPE) as proc:
    try:
        result = transcribe(proc.stdout)
        if proc.wait():
            sys.exit("Audio decoding failed")
    finally:
        if proc.poll() is None:
            proc.kill()
if a.output:
    with a.output.open("x", encoding="utf-8") as out:
        print(result, file=out)
else:
    print(result)
