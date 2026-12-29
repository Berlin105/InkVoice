"""Fetch only pinned, data-only models. Verify both cached and new files."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1] / ".local/models"
WHISPER = "ggerganov/whisper.cpp"
MODELS = {
    "turbo": (WHISPER, "ggml-large-v3-turbo-q5_0.bin", 574041195,
              "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"),
    "large": (WHISPER, "ggml-large-v3-q5_0.bin", 1081140203,
              "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1"),
    "parakeet": ("JoaoZaokk/parakeet-tdt-0.6b-v2-ggml", "ggml-parakeet-tdt-0.6b-v2-q8_0.bin", 658909748,
                 "668e1daca59c7a7b0c5072624e5c4abf99b84b60cee29cf2d0c82f1c9b97baa2"),
    "vad": ("ggml-org/whisper-vad", "ggml-silero-v6.2.0.bin", 885098,
            "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987"),
    "turbo-f16": (WHISPER, "ggml-large-v3-turbo.bin", 1624555275,
                  "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"),
    "large-f16": (WHISPER, "ggml-large-v3.bin", 3095033483,
                  "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"),
}


def provision(key):
    repo, name, size, digest = MODELS[key]
    ROOT.mkdir(parents=True, exist_ok=True)
    target = ROOT / name
    candidate = target if target.exists() else ROOT / (name + ".partial")
    if target.is_symlink() or candidate.is_symlink():
        raise SystemExit("Refusing symbolic link")
    if not candidate.exists() or candidate.stat().st_size != size:
        if candidate == target:
            raise SystemExit(f"Unexpected existing model size for {name}")
        if shutil.disk_usage(ROOT).free < size + 8 * 1024**3:
            raise SystemExit("Insufficient space to keep 8 GiB free")
        subprocess.run(["/usr/bin/curl", "--proto", "=https", "--proto-redir", "=https",
                        "-fsSL", "--retry", "2", "--max-filesize", str(size),
                        "-o", candidate, f"https://huggingface.co/{repo}/resolve/main/{name}"],
                       check=True)
    sha = hashlib.sha256()
    with candidate.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024**2), b""):
            sha.update(chunk)
    if sha.hexdigest() != digest or candidate.stat().st_size != size:
        raise SystemExit(f"Integrity check failed for {name}")
    if target != candidate:
        candidate.rename(target)
    print("Verified", name, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("models", nargs="+", choices=MODELS)
    for model in parser.parse_args().models:
        provision(model)
