"""Passage adapter for Fish Audio Drama 3, local MLX 4-bit conversion.

Built with Fish Audio. Weights are external and subject to the Fish Audio
Community License. No reference recordings or book data are saved.
"""
from functools import lru_cache
import json
from pathlib import Path
import sys

import numpy as np

# -I excludes the script directory, including our bundled support module.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from speech_pcm import render_pcm, serve

# These are Passage cast names, not built-in Fish speaker IDs. The MLX model
# needs audio to hold a voice across requests. Make each reference from scratch
# using fixed, original text and a stable role/profile seed.
ROLES = (
    ("Reed", "warm male audiobook narrator, calm American baritone"),
    ("Iris", "young woman with a clear bright American voice"),
    ("Atlas", "young man with a direct mid-range American voice"),
    ("Lily", "woman with a light, lilting British voice"),
    ("Flint", "older man with a low, slightly gravelly voice"),
    ("Ember", "mature woman with a rich low American voice"),
    ("Vale", "man with a dry, precise English accent"),
    ("June", "woman with a gentle Southern American accent"),
    ("Ash", "man with a lively youthful tenor"),
)
ANCHOR = "I thought we had lost the map, but here it is."
CUES = {"neutral": "", "curious": "[curious] ", "bright": "[cheerfully] ",
        "soft": "[whispers] ", "urgent": "[urgent] ", "somber": "[sadly] "}
PLAIN = str.maketrans({"[": "(", "]": ")", "<": "(", ">": ")"})


def load(root):
    required = ("config.json", "tokenizer.json", "codec.safetensors",
                *(f"model-{i:05d}.safetensors" for i in range(1, 7)))
    if not all((root / name).is_file() for name in required):
        raise ValueError("Incomplete Drama 3 checkpoint")
    if json.loads((root / "config.json").read_text()).get("model_type") != "fish_drama3":
        raise ValueError("Expected a local Drama 3 checkpoint")
    import mlx.core as mx
    from mlx_audio.tts.utils import load_model
    return renderer(load_model(str(root)), mx.random.seed)


def renderer(model, seed):
    sr = int(model.sample_rate)

    def synth(text, limit, **kwargs):
        chunks = []
        for part in model.generate(text=text, max_tokens=limit, **kwargs):
            if not 0 < part.token_count < limit:
                raise ValueError("Incomplete Drama 3 generation")
            chunks.append(np.asarray(part.audio, dtype=np.float32).reshape(-1))
        if not chunks:
            raise ValueError("No samples generated")
        return np.concatenate(chunks)

    @lru_cache(maxsize=32)
    def reference(role, profile):
        for attempt in range(2):
            seed(101 + role + 17 * profile + 1009 * attempt)
            try:
                audio = synth(f"[{ROLES[role][1]}] {ANCHOR}", 150)
                if len(audio) < sr or not np.isfinite(audio).all() or np.abs(audio).max() < .002:
                    raise ValueError("Invalid Drama 3 voice reference")
                return audio
            except ValueError:
                if attempt:
                    raise

    def render(u):
        role, profile = int(u["role"]), int(u.get("profile") or 0)
        if not 0 <= role < len(ROLES) or not 0 <= profile <= 255:
            raise ValueError("Invalid cast assignment")
        # Only the director's known delivery vocabulary can generate Fish tags.
        # A literal book passage cannot insert speaker or model-control tokens.
        text = u["text"].translate(PLAIN).strip(' “”"')
        cue = CUES[u.get("tone", "neutral")]
        ref = reference(role, profile)
        limit = min(1200, 60 + 17 * len(text.split()) + len(text))
        for attempt in range(2):
            seed(307 + role + 17 * profile + 1009 * attempt)
            try:
                y = synth(cue + text, limit, ref_audio=ref, ref_text=ANCHOR)
                return render_pcm(u, ROLES[role][0], y, sr, attempt)
            except ValueError:
                if attempt:
                    raise
    return render


if __name__ == "__main__":
    serve(load)
