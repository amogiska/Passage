"""Offline Breeze TTS 2 synthesis. Checkpoint and outputs are non-commercial.

Each named role is an original synthetic design. The local model first makes a
fixed short reference, then reuses that performance across different delivery
instructions. No recordings, embeddings, or book excerpts go to disk.
"""
from functools import lru_cache
import json
from pathlib import Path
import sys

# Python's -I omits the directory of this bundled script.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np
from speech_pcm import render_pcm, serve

# Match the stable role order in the Swift backend. These are Passage names,
# not Breeze presets. S0 marks one speaker inside each reference/target pair.
CAST = (
    ("Storyteller", "A mature woman narrating an audiobook in warm, resonant American English with a relaxed, fluid rhythm."),
    ("Iris", "A young woman with a bright, clear American voice and quick, conversational phrasing."),
    ("Rowan", "A young man speaking casual American English in an easy mid-range tenor, slightly raspy."),
    ("Lily", "A thoughtful woman with a low, velvety American voice and gentle, musical phrasing."),
    ("Arthur", "An older gentleman with a deep, gravelly baritone and precise British English diction."),
    ("Grace", "A poised middle-aged woman with a crisp British accent and a clear, measured voice."),
    ("Theo", "A sturdy middle-aged man with a gravelly American bass and a relaxed drawl."),
    ("Hazel", "An older woman speaking American English with an airy, lilting, slightly weathered voice."),
    ("Finn", "A young man with a light, bright tenor, lively rhythm and a mild Irish accent."),
)
DELIVERY = {
    "neutral": "Speak naturally, with subtle emphasis and a flowing conversational pace.",
    "curious": "Ask with genuine curiosity and a gentle lift in pitch.",
    "soft": "Speak in an intimate, breathy whisper, as if sharing a secret.",
    "urgent": "Call out urgently, picking up the pace with a firm, forceful voice.",
    "somber": "Speak slowly, with quiet sadness and restrained emotion.",
    "bright": "Speak with delighted warmth and a smile in your voice.",
}
ANCHOR = "I remember the garden and the path beside the river."
PLAIN = str.maketrans({"<": " ", ">": " ", "[": " ", "]": " "})


def synthesize(model, text, seed, direction, reference=None):
    # Reject early EOS and truncated runs before they can become references.
    cap = min(750, max(80, 40 + len(text.split()) * 10 + len(text) // 2))
    prompt = {} if reference is None else dict(ref_audio=reference, ref_text=ANCHOR)
    chunk, = model.generate(
        text=text, voice="S0", seed=seed, instruct=direction, cfg_scale=4.0,
        temperature=0.82, max_tokens=cap, split_pattern=None, **prompt
    )
    if not 0 < chunk.token_count < cap:
        raise ValueError("Breeze returned an incomplete clip")
    audio = np.asarray(chunk.audio, dtype=np.float32).reshape(-1)
    if (len(audio) < model.sample_rate * max(0.12, len(text.split()) * 0.1)
            or not np.isfinite(audio).all() or np.max(np.abs(audio)) < 0.004):
        raise ValueError("Invalid Breeze audio")
    return audio


def renderer(model):
    @lru_cache(maxsize=32)
    def anchor(role, profile):
        design = CAST[role][1]
        if profile:
            colors = ("low and resonant", "light and airy", "rich and husky", "bright and precise")
            design += " Keep the voice " + colors[(profile - 1) % len(colors)] + "."
        seed = 1000 + 10 * profile + role
        try:
            return synthesize(model, ANCHOR, seed, design)
        except ValueError:
            # A failed seed would otherwise strand this role even on restart.
            return synthesize(model, ANCHOR, seed + 10000, design)

    def render(request):
        role = request["role"]
        profile = request.get("profile") or 0
        if not 0 <= role < len(CAST) or not 0 <= profile <= 255:
            raise ValueError("Invalid cast")
        direction = DELIVERY[request["tone"]]
        text = request["text"].strip().strip('“”"').strip()
        # Keep markup in untrusted book text separate from model controls.
        text = text.translate(PLAIN).strip()
        if not text:
            raise ValueError("Empty turn")
        if text.endswith(","):
            text = text[:-1] + "."
        reference = anchor(role, profile)
        for attempt in range(2):
            try:
                samples = synthesize(model, text, 5000 + profile * 20 + role * 2 + attempt,
                                     direction, reference)
                return render_pcm(request, CAST[role][0], samples, model.sample_rate, attempt)
            except ValueError:
                if attempt:
                    raise

    return render


def load(model_path):
    if json.loads((model_path / "config.json").read_text())["model_type"] != "breeze_tts":
        raise ValueError("Expected a local Breeze TTS 2 checkpoint")
    from mlx_audio.tts.utils import load_model
    return renderer(load_model(model_path))


if __name__ == "__main__":
    serve(load)
