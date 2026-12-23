"""Bake the announcer into short PCM cues. No TTS, resampling or reverb at runtime."""
from pathlib import Path
import subprocess

import numpy as np
from scipy import signal
import soundfile as sf

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "cues"
SR = 48000
rng = np.random.default_rng(481)
# Start, end and desired direct speech duration in seconds in a single take.
CUTS = {
    "three": (.018, .640, .59),
    "two": (1.104, 1.662, .57),
    "one": (1.958, 2.490, .59),
    "fight": (2.832, 3.498, .76),
    "ko": (4.064, 4.995, .99),
    "perfect": (5.390, 6.250, .88),
}


def band(x, low, high):
    return signal.sosfilt(signal.butter(2, (low, high), 'bandpass', fs=SR, output='sos'), x)


def tempo(x, rate):
    if abs(rate - 1.) < .02:
        return x
    args = ['ffmpeg', '-v', 'error', '-f', 'f32le', '-ar', str(SR), '-ac', '1',
            '-i', '-', '-af', f'atempo={rate}', '-f', 'f32le', '-']
    raw = subprocess.run(args, input=x.astype('<f4').tobytes(), stdout=subprocess.PIPE, check=True).stdout
    return np.frombuffer(raw, dtype='<f4').astype(float)


def bake(word, x, seconds):
    # Room reflections sit behind the direct consonants.
    end = word in ('fight', 'ko', 'perfect')
    x = band(x, 66, 11000)
    x += .29 * band(x, 1100, 4200) + .16 * band(x, 100, 315)
    x = tempo(x, np.clip(len(x) / (seconds * SR), .82, 1.42))
    x *= .225 / np.sqrt(np.mean(x*x))
    x = np.tanh(1.35*x)
    x[:144] *= np.linspace(0, 1, 144)
    x[-480:] *= np.linspace(1, 0, 480)
    length = len(x) + round(SR * (1.15 if end else .42))
    bus = []
    for channel in range(2):
        tail = .29 if end else .15
        t = np.arange(round(SR * tail * 3.8)) / SR
        impulse = band(rng.standard_normal(len(t)), 180, 5200) * np.exp(-t / tail)
        impulse[:int(SR * (.037 + .018 * channel))] = 0
        impulse *= (.27 if end else .17) / np.linalg.norm(impulse)
        channel_mix = np.zeros(length)
        channel_mix[:len(x)] = x
        y = signal.oaconvolve(x, impulse)
        channel_mix[:min(length, len(y))] += y[:length]
        for delay, gain in [(.045 + .014 * channel, .12), (.105 + .04 * channel, .09)]:
            at = int(SR * delay)
            channel_mix[at:at+len(x)] += gain * x
        bus.append(channel_mix)
    y = np.array(bus).T
    y[-3600:] *= np.linspace(1, 0, 3600)[:, None]
    y *= .90 / np.abs(y).max()
    sf.write(OUT / ('vo_' + word + '.wav'), y, SR, subtype="PCM_16")


raw, sr = sf.read(HERE / "arena-dry.wav")
for name, (start, stop, duration) in CUTS.items():
    part = raw[round(start * sr):round(stop * sr)]
    bake(name, signal.resample_poly(part, SR, round(sr * .902)), duration)
