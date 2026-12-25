"""No-network worker checks. Run with the existing MLX venv, -I -B.

Omit the model path for lightweight tests. Supply a local Drama 3 model
directory to exercise actual MLX synthesis over the same pipes as Passage.
"""
import base64
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from types import SimpleNamespace
import unittest
import wave

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import fish_worker as fish
from speech_pcm import render_pcm


def request(role=1, text="Did you find the broken compass?", tone="curious", profile=0):
    return dict(role=role, text=text, tone=tone, profile=profile, tailMS=110)


def inspect(packet, u):
    raw = base64.b64decode(packet["wav"], validate=True)
    with wave.open(io.BytesIO(raw)) as f:
        assert f.getnchannels() == 1 and f.getsampwidth() == 2
        duration = f.getnframes() / f.getframerate()
        samples = np.frombuffer(f.readframes(f.getnframes()), dtype="<i2")
        assert 10 < max(np.abs(samples)) < 32767
    assert packet["voice"] == fish.ROLES[u["role"]][0]
    times = packet["starts"]
    assert len(times) == len([w for w in u["text"].split() if any(c.isalnum() for c in w)])
    assert times == sorted(times) and 0 <= times[0] <= times[-1] < duration
    return raw, duration


class FakeModel:
    sample_rate = 24000

    def __init__(self):
        self.calls = []

    def generate(self, text, **kwargs):
        self.calls.append((text, kwargs))
        yield SimpleNamespace(token_count=22, audio=np.full(self.sample_rate, 0.15, dtype=np.float32))


class TestAdapter(unittest.TestCase):
    def setUp(self):
        self.fake = FakeModel()
        self.seeds = []
        self.render = fish.renderer(self.fake, self.seeds.append)

    def test_reference_key_ignores_delivery_and_book_text(self):
        for u in [request(), request(2), request(1, "Hurry up!", "urgent"), request(profile=1)]:
            inspect(self.render(u), u)
        turns = [kw["ref_audio"] for text, kw in self.fake.calls if "ref_audio" in kw]
        self.assertIs(turns[0], turns[2])
        self.assertIsNot(turns[0], turns[1])
        self.assertIsNot(turns[0], turns[3])
        self.assertEqual(len(self.fake.calls), 7)
        self.assertEqual(self.seeds[1], self.seeds[4])

    def test_resume_without_opening_mark_rebuilds_assigned_reference(self):
        # Simulate destroying the worker and starting on a continuation line.
        # Compare the actual reference prompt and seed, not just role labels.
        def probe(role, profile, cold):
            model = FakeModel()
            seeds = []
            render = fish.renderer(model, seeds.append)
            if not cold:
                render(request(0, "The door was open.", "neutral"))
                render(request(1, "How can that be?", "curious"))
            before = len(model.calls)
            u = request(role, "and the light came through.”", "soft", profile)
            reply = render(u)
            inspect(reply, u)
            anchor, turn = model.calls[before:]
            self.assertIn(fish.ROLES[role][1], anchor[0])
            self.assertIn("ref_audio", turn[1])
            self.assertEqual(turn[1]["ref_text"], fish.ANCHOR)
            return anchor[0], seeds[-2], seeds[-1]

        cold = probe(2, 0, True)
        self.assertEqual(cold, probe(2, 0, False))
        self.assertNotEqual(cold[1], probe(2, 1, True)[1])
        references = [probe(i, 0, True) for i in range(9)]
        self.assertEqual(len({prompt for prompt, _, _ in references}), 9)
        self.assertEqual(len({seed for _, seed, _ in references}), 9)

    def test_only_director_cues_are_interpreted(self):
        for tone, cue in fish.CUES.items():
            self.render(request(1, "[laughter] <|speaker:7|> Test.", tone))
            text = self.fake.calls[-1][0]
            self.assertTrue(text.startswith(cue))
            self.assertNotIn("[laughter]", text)
            self.assertNotIn("<|speaker:", text)
        for u in [request(-1), request(9), request(profile=256)]:
            with self.assertRaises(ValueError):
                self.render(u)

    def test_reference_retry_on_truncation(self):
        normal = self.fake.generate
        def truncate_once(text, **kwargs):
            if len(self.seeds) == 1:
                yield SimpleNamespace(token_count=kwargs["max_tokens"])
            else:
                yield from normal(text, **kwargs)
        self.fake.generate = truncate_once
        inspect(self.render(request()), request())
        self.assertEqual(self.seeds, [102, 1111, 308])

    def test_assets_are_required_before_mlx_import(self):
        with tempfile.TemporaryDirectory() as path:
            with self.assertRaises(ValueError):
                fish.load(Path(path))

    def test_pcm_rejects_invalid_samples(self):
        for y in [np.zeros(16000), np.full(16000, np.nan), np.ones(4)]:
            with self.assertRaises(ValueError):
                render_pcm(request(), "Iris", y, 16000)


def exercise(model):
    start = time.monotonic()
    with subprocess.Popen([sys.executable, "-I", "-B", str(ROOT / "fish_worker.py"), model],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        turns = [request(), request(0, "The light was fading fast.", "neutral"),
                 request(2, "I found it by the stairs.", "neutral"),
                 request(1, "Keep your voice down.", "soft"), request()]
        first = None
        for u in turns:
            child.stdin.write(json.dumps(u).encode() + b"\n")
            child.stdin.flush()
            response = json.loads(child.stdout.readline())
            raw, duration = inspect(response, u)
            print(response["voice"], u["tone"], "audio %.2fs wall %.2fs" %
                  (duration, time.monotonic() - start), flush=True)
            if first is None:
                first = raw
            start = time.monotonic()
        print("Exact repeated waveform:", first == raw, flush=True)
        child.stdin.close()
        assert child.wait() == 0


if __name__ == "__main__":
    if not unittest.main(argv=sys.argv[:1], exit=False).result.wasSuccessful():
        sys.exit(1)
    if len(sys.argv) > 1:
        exercise(sys.argv[1])
