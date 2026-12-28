"""Run from the checkout root. Writes synthetic fixtures and scores only."""
from array import array
import argparse
import json
from pathlib import Path
import random
import statistics
import subprocess
import sys
import tempfile
import wave

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "Scripts"))
from models import MODELS, ROOT, provision

CLIPS = {
    "everyday": ["Please leave the blue notebook beside the window before you go."],
    "names": ["Veloran and Taviri followed the river all the way to Moonspire."],
    "repetition": ["I, I thought the door was open. No, the other door. Let me think about it."],
    "technical": ["The database migration failed because the server rejected the connection."],
    "pause": ["After the last train", 1.1, "there was nothing left to do but walk."],
    "prompt": ["Read the first paragraph again and tell me where the narrator changes her mind. "
               "Keep the dialogue exactly as it is and explain how the ending would change "
               "if the letter arrived on Tuesday instead of Friday."],
    "noise": ["The lantern flickered twice before the room went dark."],
    "silence": [4.0],
}
OUT = ROOT.parent / "comparison"
RATE = 16000


def synthesize(sentence):
    with tempfile.TemporaryDirectory(dir=OUT) as folder:
        src, dst = (Path(folder) / f"clip.{ext}" for ext in ("aiff", "wav"))
        subprocess.run(["/usr/bin/say", "-v", "Samantha", "-o", src, sentence], check=True)
        subprocess.run(["/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1",
                        src, dst], check=True)
        with wave.open(str(dst)) as audio:
            pcm = array("h", audio.readframes(audio.getnframes()))
            if len(pcm) < RATE // 4 or not any(pcm):
                raise SystemExit("Local speech synthesis failed to produce speech")
            return pcm


def fixtures():
    for key, parts in CLIPS.items():
        samples = array("h")
        for part in parts:
            samples.extend(synthesize(part) if isinstance(part, str) else [0] * int(RATE * part))
        if key == "noise":
            rng = random.Random(42)
            for i, sample in enumerate(samples):
                samples[i] = max(-32768, min(32767, sample + rng.randint(-550, 550)))
        with wave.open(str(OUT / (key + ".wav")), "wb") as audio:
            audio.setparams((1, 2, RATE, 0, "NONE", ""))
            audio.writeframes(samples.tobytes())
        (OUT / (key + ".txt")).write_text(" ".join(s for s in parts if isinstance(s, str)))


def compare(key):
    model = "apple"
    if key != "apple":
        provision(key)
        model = ROOT / MODELS[key][1]
    result = subprocess.run([".build/debug/inkvoice-eval", model,
                             *(OUT / (k + ".wav") for k in CLIPS)],
                            stdout=subprocess.PIPE, check=True, timeout=300)
    report = json.loads(result.stdout)
    report["clips"] = list(CLIPS)
    (OUT / (key + ".json")).write_text(json.dumps(report, indent=2))
    warm = [r for r in report["measurements"] if r["pass"] == 2]
    speech = [r for r in warm if r["score"]["referenceWords"]]
    errors = sum(r["score"]["wordErrors"] for r in speech)
    words = sum(r["score"]["referenceWords"] for r in speech)
    median = statistics.median(r["decodeSeconds"] for r in speech)
    print(f"{key} errors {errors}/{words} ({errors/words:.1%}), silence words "
          f"{warm[-1]['score']['hypothesisWords']}, load {report['loadSeconds']:.3f}s, "
          f"first {report['measurements'][0]['decodeSeconds']:.3f}s, "
          f"warm median {median:.3f}s, peak RSS {report['peakRSSBytes']/2**20:.0f} MiB",
          flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generate", action="store_true")
    parser.add_argument("engines", nargs="+", choices=["apple", *[m for m in MODELS if m != "vad"]])
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    if args.generate:
        fixtures()
    for engine in args.engines:
        compare(engine)
