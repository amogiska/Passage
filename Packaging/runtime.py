"""Explicit, user-initiated local runtime setup. Never imported by the reader."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import signal
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
LOCK = HERE / "requirements.lock"
MANIFEST = json.loads((HERE / "model.json").read_text())
SUPPORT = Path.home() / "Library/Application Support/Passage"
ROOT = SUPPORT / "Runtime"
PYTHON = ROOT / "venv/bin/python"


def valid(path, digest):
    if not path.is_file():
        return False
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest() == digest


def weights(root, download):
    for name, expected in MANIFEST["files"].items():
        if Path(name).is_absolute() or ".." in Path(name).parts:
            raise ValueError("Invalid model filename")
        dest = root / "model" / name
        if not valid(dest, expected):
            if not download:
                raise SystemExit(f"Missing or damaged model file: {name}")
            dest.parent.mkdir(parents=True, exist_ok=True)
            url = f"https://huggingface.co/{MANIFEST['repo']}/resolve/{MANIFEST['revision']}/{name}"
            print("Downloading", name, flush=True)
            with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as out:
                partial = Path(out.name)
            try:
                subprocess.run(["/usr/bin/curl", "-q", "--proto", "=https", "--proto-redir",
                                "=https", "-fsSL", "--retry", "3", "--connect-timeout", "30",
                                "--speed-time", "90", "--speed-limit", "1024",
                                url, "-o", str(partial)], check=True)
                if not valid(partial, expected):
                    raise SystemExit(f"Checksum mismatch: {name}")
                partial.replace(dest)
            finally:
                partial.unlink(missing_ok=True)
        print("Verified", name, flush=True)


def verify(root, *, dependencies_only=False):
    if not dependencies_only:
        weights(root, False)
    code = """import importlib.metadata as metadata,sys,json
for name,version in json.loads(sys.argv[1]).items():
    if metadata.version(name) != version:
        raise SystemExit('Version mismatch: '+name)
from mlx_audio.tts.utils import load_model
"""
    pins = dict(re.findall(r"^([\w.-]+)==([^\s]+)", LOCK.read_text(), re.M))
    env = dict(os.environ, HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
               HF_HUB_DISABLE_TELEMETRY="1", HOME=str(root))
    subprocess.run([str(root / "venv/bin/python"), "-I", "-B", "-c", code,
                    json.dumps(pins)], check=True, env=env)
    print(f"Verified {len(pins)} dependencies and local MLX Audio import.")


def stop(_signum, _frame):
    # subprocess.run terminates its child on an exception. This also lets
    # the model downloader discard an unverified temporary file.
    raise SystemExit("Installation cancelled.")


def main():
    signal.signal(signal.SIGTERM, stop)
    args = argparse.ArgumentParser(description=__doc__)
    group = args.add_mutually_exclusive_group(required=True)
    group.add_argument("--verify", action="store_true")
    group.add_argument("--download", action="store_true")
    group.add_argument("--migrate", type=Path, metavar="OLD_RUNTIME")
    group.add_argument("--dependencies-only", action="store_true")
    options = args.parse_args()
    if sys.version_info[:2] != (3, 12) or platform.system() != "Darwin" or platform.machine() != "arm64":
        raise SystemExit("Use native Python 3.12 on an Apple Silicon Mac.")
    os.umask(0o077)
    if options.verify:
        verify(ROOT)
        return
    SUPPORT.mkdir(parents=True, exist_ok=True)
    if options.migrate:
        source = options.migrate.resolve()
        if ROOT.exists():
            raise SystemExit("Existing runtime left intact. Use --verify.")
        verify(source)
        with tempfile.TemporaryDirectory(dir=SUPPORT) as staging:
            runtime = Path(staging) / "Runtime"
            runtime.mkdir()
            for folder in ["model", "venv"]:
                subprocess.run(["/bin/cp", "-cR", str(source / folder), str(runtime)], check=True)
            (runtime / "tmp").mkdir()
            verify(runtime)
            runtime.rename(ROOT)
    else:
        print("Preparing isolated Python environment", flush=True)
        (ROOT / "tmp").mkdir(parents=True, exist_ok=True)
        if not PYTHON.exists():
            subprocess.run([sys.executable, "-I", "-m", "venv", str(ROOT / "venv")], check=True)
        if subprocess.run([str(PYTHON), "-I", "-m", "pip", "--version"],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode:
            subprocess.run([str(PYTHON), "-I", "-m", "ensurepip"], check=True)
        # Python 3.12 can bundle pip 25.3, which treats some MLX Audio
        # optional feature names as version strings even with --no-deps.
        with tempfile.TemporaryDirectory(dir=ROOT / "tmp") as stage:
            bootstrap = Path(stage) / "pip.lock"
            bootstrap.write_text("pip==26.1.2 --hash=sha256:382ff9f685ee3bc25864f820aa50505825f10f5458ffff07e30a6d96e5715cab\n")
            subprocess.run([str(PYTHON), "-I", "-m", "pip", "--isolated", "--disable-pip-version-check",
                            "install", "--no-deps", "--quiet", "--no-cache-dir", "--require-hashes",
                            "--only-binary=:all:", "--index-url", "https://pypi.org/simple",
                            "-r", str(bootstrap)], check=True)
        print("Installing verified speech packages", flush=True)
        subprocess.run([str(PYTHON), "-I", "-m", "pip", "--isolated", "--disable-pip-version-check",
                        "install", "--no-deps", "--quiet", "--no-cache-dir", "--require-hashes", "--only-binary=:all:", "--index-url",
                        "https://pypi.org/simple", "-r", str(LOCK)], check=True)
        if not options.dependencies_only:
            weights(ROOT, True)
        verify(ROOT, dependencies_only=options.dependencies_only)


if __name__ == "__main__":
    main()
