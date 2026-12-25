"""Local speech helpers for MLX workers that return untimed, mono audio."""
import base64
import io
import json
import os
from pathlib import Path
import re
import sys
import wave

import numpy as np


def serve(load):
    """Load one explicit local checkpoint, then process one utterance per line."""
    root = Path(sys.argv[1]).resolve(strict=True)
    if not root.is_dir():
        raise ValueError("Local checkpoint folder required")
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                      HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
    # Isolate native library messages from the response pipe.
    with os.fdopen(os.dup(1), "wb") as output:
        os.dup2(2, 1)
        render = load(root)
        for line in sys.stdin.buffer:
            record = render(json.loads(line))
            output.write(json.dumps(record, allow_nan=False, separators=(",", ":")).encode() + b"\n")
            output.flush()


def render_pcm(u, voice, audio, sample_rate, attempt=0):
    """Return a Rendered packet. Positions are estimates, not forced alignment."""
    sr = int(sample_rate)
    y = np.asarray(audio, dtype=np.float32).reshape(-1)
    words = [w for w in u["text"].split() if any(c.isalnum() for c in w)]
    if (not words or sr < 8000 or sr > 192000 or len(y) < sr * max(.12, len(words) * .08)
            or not np.isfinite(y).all()):
        raise ValueError("Invalid speech audio")

    # Preserve the start of soft consonants and avoid counting padded silence.
    hop = sr // 100
    frames = y[:len(y) // hop * hop].reshape(-1, hop)
    rms = np.sqrt(np.mean(frames ** 2, axis=1))
    active = rms > max(.0005, .018 * float(rms.max()))
    sound = np.flatnonzero(active)
    if not len(sound):
        raise ValueError("Silent speech")
    first = max(0, int(sound[0]) - 5)
    last = min(len(rms), int(sound[-1]) + 9)
    y = y[first * hop:last * hop].copy()
    if len(y) < sr * max(.10, len(words) * .08):
        raise ValueError("Short speech")

    # Normalize varying speaker levels while retaining dynamics within the turn.
    target = {"soft": .062, "urgent": .092}.get(u.get("tone"), .079)
    y *= min(4., target / float(np.sqrt(np.mean(rms[active] ** 2))), .94 / float(np.abs(y).max()))
    fade = np.linspace(0., 1., sr // 200)
    y[:len(fade)] *= fade
    y[-len(fade):] *= fade[::-1]
    pause = min(2000, max(0, int(u.get("tailMS", 235))))
    pad = max(0, round(sr * pause / 1000) - (last - 1 - int(sound[-1])) * hop)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wav:
        wav.setparams((1, 2, sr, 0, "NONE", "not compressed"))
        wav.writeframes((y * 32767).astype("<i2").tobytes() + bytes(2 * pad))

    # Keep exactly one onset per spoken source word, excluding control tags.
    # Long words take longer. Quiet frames consume less of the word budget.
    weights = np.array([1.6 + min(15, sum(c.isalnum() for c in w)) ** .9
                        + (1.4 if re.search(r"[,:;.!?…]", w) else 0.) for w in words])
    fractions = (weights.cumsum() - weights) / weights.sum()
    clock = np.cumsum(np.where(active[first:last], 1., .18))
    starts = np.searchsorted(clock, fractions * clock[-1]) * hop / sr
    return dict(voice=voice, attempt=attempt, starts=starts.tolist(),
                wav=base64.b64encode(buf.getvalue()).decode("ascii"))
