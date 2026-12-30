"""Install pinned, per-user LocalScribe engines. No credentials or sudo needed."""

import argparse
import fcntl
import gzip
import hashlib
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path.home() / ".local/share/localscribe"
ASR_REV = "ded454fb883c967cbb970a866170ada4b7f85fc9"
ASR_FILES = {
    "ar.tzf": "9d7104277ee5cb5e6e2b66ad135ea1eea841ea43b1eb4108227e1ad47bcfaf41",
    "en-ru-uk.tzf": "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69",
    "tinylid.bin": "fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc",
    "silero_vad.onnx": "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31",
    "tinypar.tpar": "0a1d94dd4580a67ba3a38946ff66681e2640bf02e411604410a12b6103896ac9",
}
JAIS_REV = "370ec6f29fb98f0bc2be0f82d32499433f973d60"
JAIS_FILE = "Jais-3-7B-Q4_K_M.gguf"
JAIS_SHA = "a8caa7fecf38d064f216f66d3d59641c1fbefdca9756af0703f4a872ab852eeb"
LLAMA_URL = "https://github.com/ggml-org/llama.cpp/releases/download/b13808/llama-b13808-bin-macos-arm64.tar.gz"
LLAMA_SHA = "e2c3e96593d392cb60bea0dc953b2e5a6efe00d16dae13a80771da6aee1c81ae"


def run(*args, cwd=None):
    subprocess.run(args, cwd=cwd, check=True)


def verify(path, expected):
    sha = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            sha.update(block)
    if sha.hexdigest() != expected:
        raise SystemExit(f"Checksum failed: {path}. Remove this file and retry.")
    print(f"Verified {path.name}", flush=True)


def download(url, dest, expected):
    if not dest.exists():
        part = dest.with_name(dest.name + ".part")
        print(f"Downloading {dest.name} ...", flush=True)
        run(
            "/usr/bin/curl",
            "--fail",
            "--location",
            "--proto",
            "=https",
            "--proto-redir",
            "=https",
            "--progress-bar",
            "--retry",
            "4",
            "--connect-timeout",
            "30",
            "--speed-time",
            "90",
            "--speed-limit",
            "1024",
            "--continue-at",
            "-",
            "--output",
            part,
            url,
        )
        verify(part, expected)
        part.replace(dest)
    else:
        verify(dest, expected)


def dictation(tmp):
    root = ROOT / "tinyasr"
    lib = root / "libtinyasr.dylib"
    if lib.exists() and all((root / "models" / f).exists() for f in ASR_FILES):
        for f, digest in ASR_FILES.items():
            verify(root / "models" / f, digest)
        return
    if not shutil.which("cargo"):
        sys.exit("Install a current Rust toolchain first (see README).")
    checkout = tmp / "tinyasr-src"
    run("git", "init", "-q", checkout)
    run(
        "git",
        "remote",
        "add",
        "origin",
        "https://github.com/dkaraush/tinyasr.git",
        cwd=checkout,
    )
    # A partial clone avoids downloading the other language models.
    run(
        "git",
        "-c",
        "protocol.version=2",
        "fetch",
        "--depth=1",
        "--filter=blob:none",
        "--no-tags",
        "origin",
        ASR_REV,
        cwd=checkout,
    )
    run(
        "git",
        "checkout",
        ASR_REV,
        "--",
        "Cargo.toml",
        "LICENSE",
        "src",
        *(f"models/{name}.gz" for name in ASR_FILES),
        cwd=checkout,
    )
    run(
        "cargo",
        "rustc",
        "--offline",
        "--release",
        "--features",
        "c-api",
        "--lib",
        "--crate-type",
        "cdylib",
        "--target-dir",
        tmp / "target",
        cwd=checkout,
    )
    (root / "models").mkdir(parents=True, exist_ok=True)
    for name, digest in ASR_FILES.items():
        path = tmp / name
        with (
            gzip.open(checkout / "models" / (name + ".gz")) as src,
            path.open("wb") as out,
        ):
            shutil.copyfileobj(src, out)
        verify(path, digest)
        path.replace(root / "models" / name)
    shutil.copyfile(checkout / "LICENSE", root / "LICENSE")
    (tmp / "target/release/libtinyasr.dylib").replace(lib)


def translation(tmp):
    root = ROOT / "jaistranslate"
    root.mkdir(exist_ok=True, mode=0o700)
    runtime = root / "runtime"
    if not (runtime / "llama-server").exists():
        archive = tmp / "llama.tar.gz"
        download(LLAMA_URL, archive, LLAMA_SHA)
        stage = tmp / "runtime"
        stage.mkdir()
        run("/usr/bin/tar", "-xzf", archive, "-C", stage, "--strip-components=1")
        run("codesign", "--verify", "--strict", stage / "llama-server")
        run(stage / "llama-server", "--version")
        stage.rename(runtime)
    model = root / JAIS_FILE
    # An existing download may be reused, but is subject to the same checksum.
    cached = os.getenv("JAIS_GGUF")
    if cached and not model.exists():
        verify(Path(cached), JAIS_SHA)
        run("/bin/cp", "-c", Path(cached), tmp / JAIS_FILE)
        (tmp / JAIS_FILE).replace(model)
    download(
        f"https://huggingface.co/IFM/Jais-3-7B-GGUF/resolve/{JAIS_REV}/{JAIS_FILE}",
        model,
        JAIS_SHA,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", choices=["dictation", "translation"])
    args = parser.parse_args()
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        sys.exit(
            "LocalScribe needs an Apple Silicon Mac running a native arm64 terminal."
        )
    os.umask(0o077)
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (ROOT / "setup.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with tempfile.TemporaryDirectory(dir=ROOT) as folder:
            (translation if args.engine == "translation" else dictation)(Path(folder))
    print(f"{args.engine.capitalize()} ready. Restart LocalScribe if it is running.")


if __name__ == "__main__":
    main()
