"""Numeric acoustic checks for the six synthetic Return.txt test clips.

Usage: .trial/venv/bin/python -I -B Checks/ReturnAudio.py build/fish-first
Optional second prefix compares exact output after a fresh launch. These are
coarse acoustic proxies. Phonemes, prosody and short turns also affect them.
"""
import io
import itertools
import math
from pathlib import Path
import statistics
import sys
import wave

import numpy as np
from scipy.fft import dct
from scipy.signal import resample_poly

SPEAKERS = ("Mira", "Narrator", "Owen", "Narrator", "Narrator", "Mira")


def measure(data):
    with wave.open(io.BytesIO(data)) as f:
        assert f.getsampwidth() == 2 and f.getnchannels() == 1
        sr = f.getframerate()
        duration = f.getnframes() / sr
        y = np.frombuffer(f.readframes(f.getnframes()), dtype="<i2") / 32768.
    assert np.isfinite(duration) and duration > .10 and np.max(np.abs(y)) > .005
    # Use the same 12 kHz analysis bandwidth on all four sample rates.
    divisor = math.gcd(12000, sr)
    y = resample_poly(y, 12000 // divisor, sr // divisor)
    windows = np.lib.stride_tricks.sliding_window_view(y, 600)[::120]
    windows = windows[np.mean(windows ** 2, axis=1) > .0006]
    if not len(windows):
        return duration, None
    # Autocorrelation on 50 ms frames. Search for fundamental periods
    # corresponding to 80–400 Hz, discarding weakly periodic frames.
    power = abs(np.fft.rfft(windows * np.hanning(600), n=2048)) ** 2
    corr = np.fft.irfft(power)
    corr /= np.maximum(corr[:, :1], 1e-12)
    lags = 30 + np.argmax(corr[:, 30:150], axis=1)
    voiced = corr[np.arange(len(lags)), lags] > .43
    if voiced.sum() < 4:
        return duration, None
    pitch = round(float(np.median(12000 / lags[voiced])), 1)
    # Summarize the log spectral envelope in 33 mel-spaced bands. Drop the
    # constant coefficient to reduce the effect of recording level.
    edges = np.linspace(np.log1p(70 / 700), np.log1p(5300 / 700), 34)
    bins = np.round(700 * np.expm1(edges) * 2048 / 12000).astype(int)
    mel = np.stack([power[voiced, a:b].mean(axis=1) for a, b in zip(bins, bins[1:])], axis=1)
    cep = dct(np.log(mel + 1e-5), norm="ortho")[:, 1:14]
    return duration, (pitch, cep.mean(axis=0))


def analyze(prefix, second=None):
    measures = {}
    for i, speaker in enumerate(SPEAKERS, 1):
        raw = Path(f"{prefix}-{i}.wav").read_bytes()
        duration, result = measure(raw)
        if result:
            measures[i] = result
        hz = str(result[0]) if result else "insufficient voiced frames"
        same = "" if not second else "exact replay=" + str(raw == Path(f"{second}-{i}.wav").read_bytes())
        print(i, speaker, f"{duration:.2f}s", hz, "Hz", same)
    for group, matches in [
        ("Mira", lambda a, b: a == b == "Mira"),
        ("Narrator", lambda a, b: a == b == "Narrator"),
        ("different roles", lambda a, b: a != b),
    ]:
        pairs = [(measures[i], measures[j]) for i, j in itertools.combinations(measures, 2)
                 if matches(SPEAKERS[i-1], SPEAKERS[j-1])]
        if pairs:
            pitch = statistics.median(abs(a[0] - b[0]) for a, b in pairs)
            timbre = statistics.median(math.dist(a[1], b[1]) for a, b in pairs)
            print(group, "pairs", len(pairs), f"median pitch gap {pitch:.1f} Hz, cepstral distance {timbre:.2f}")


if __name__ == "__main__":
    analyze(*sys.argv[1:])
