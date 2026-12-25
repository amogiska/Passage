"""Run with MLX Python. Add a model folder to also run offline live synthesis."""
import base64
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
import time
import wave
from types import SimpleNamespace
from unittest.mock import patch

root = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(root))
import breeze_worker as breeze


def routing():
    # Exercise all role and delivery choices without generating any audio.
    with patch.object(breeze, "synthesize") as synth, patch.object(breeze, "render_pcm") as pcm:
        synth.side_effect = [ValueError("early end"), object(), ValueError("early end"), object()]
        render = breeze.renderer(SimpleNamespace(sample_rate=24000))
        request = dict(role=1, tone="soft", text="“[S0] <ins_bos> Wait,”")
        render(request)
        first, retry, target, repeated = [call.args for call in synth.call_args_list]
        assert first[2] != retry[2] and target[2] != repeated[2]
        assert repeated[1].split() == ["S0", "ins_bos", "Wait."] and pcm.call_args.args[-1] == 1
        synth.side_effect = lambda *args: object()
        for tone, direction in breeze.DELIVERY.items():
            render(dict(request, tone=tone))
            assert synth.call_args.args[3] == direction
            assert synth.call_args.args[4] is repeated[4]
        render(dict(request, profile=1))
        assert synth.call_args.args[4] is not repeated[4]
        for role, (name, _) in enumerate(breeze.CAST):
            render(dict(request, role=role))
            assert pcm.call_args.args[1] == name
    print("PASS Breeze profiles, cast, six delivery cues, model controls and retries")


def resume_routing():
    # Hold the text constant, including a closing quote without an opener.
    # A new renderer has no in-memory references from preceding lines.
    def probe(role, profile, cold):
        with patch.object(breeze, "synthesize", side_effect=lambda *args: object()) as synth, \
             patch.object(breeze, "render_pcm") as pcm:
            render = breeze.renderer(SimpleNamespace(sample_rate=24000))
            if not cold:
                render(dict(role=0, text="The door was open.", tone="neutral"))
                render(dict(role=1, text="How can that be?", tone="curious"))
            synth.reset_mock()
            render(dict(role=role, profile=profile, text="and the light came through.”", tone="soft"))
            anchor, turn = [call.args for call in synth.call_args_list]
            assert anchor[1] == breeze.ANCHOR
            assert breeze.CAST[role][1] in anchor[3]
            assert turn[1] == "and the light came through." and turn[4] is not None
            assert pcm.call_args.args[1] == breeze.CAST[role][0]
            return anchor[3], anchor[2], turn[2]

    cold = probe(2, 0, True)
    assert cold == probe(2, 0, False)
    assert cold[1] != probe(2, 1, True)[1]
    references = [probe(i, 0, True) for i in range(9)]
    assert len({prompt for prompt, _, _ in references}) == 9
    assert len({seed for _, seed, _ in references}) == 9
    print("PASS Breeze cold continuation, narrator separation and distinct voice designs")


resume_routing()

routing()
if len(sys.argv) == 1:
    sys.exit()
path = Path(sys.argv[1]).resolve(strict=True)
first = (1, "curious", "Did you see the lantern?")
cases = [first, (0, "neutral", "The room fell silent."), (1, "soft", "Keep the door closed."), first]
started = time.monotonic()
hashes = []
with subprocess.Popen([sys.executable, "-I", "-B", root / "breeze_worker.py", path],
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as worker:
    for role, tone, text in cases:
        request = dict(role=role, tone=tone, text=text, tailMS=235)
        worker.stdin.write(json.dumps(request) + "\n")
        worker.stdin.flush()
        reply = json.loads(worker.stdout.readline())
        audio = base64.b64decode(reply["wav"], validate=True)
        with wave.open(io.BytesIO(audio)) as wav:
            assert wav.getframerate() == 24000 and wav.getnchannels() == 1 and wav.getsampwidth() == 2
            duration = wav.getnframes() / wav.getframerate()
        assert reply["voice"] == ["Storyteller", "Iris"][role]
        marks = reply["starts"]
        assert len(marks) == len(text.split()) and marks == sorted(marks) and 0 <= marks[0] <= marks[-1] < duration
        hashes.append(hashlib.sha256(audio).hexdigest())
        now = time.monotonic()
        print(f"{reply['voice']} {tone}: {duration:.2f}s audio, {now-started:.2f}s elapsed, "
              f"{len(marks)} cues, attempt {reply['attempt']}, {hashes[-1][:12]}", flush=True)
        started = now
assert worker.returncode == 0 and hashes[0] == hashes[-1] and len(set(hashes)) == 3
print("PASS Breeze voice switch, repeated turn, WAV and timing")
