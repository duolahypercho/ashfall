"""Offline ASHFALL cues. Run with numpy, scipy and soundfile, no runtime synth."""
from pathlib import Path
import subprocess

import numpy as np
from scipy import signal
import soundfile as sf

OUT = Path(__file__).resolve().parents[1] / 'cues'
OUT.mkdir(exist_ok=True)
SR = 48000
BEAT = 60 / 160
D = 146.83238
rng = np.random.default_rng(7046)
TAU = 2 * np.pi


def time(seconds):
    return np.arange(round(SR * seconds)) / SR


def env(t, attack, release):
    return np.minimum(1., t / attack) * np.exp(-t / release)


def noise(t, low, high):
    band = signal.butter(2, (low, high), 'bandpass', fs=SR, output='sos')
    n = signal.sosfilt(band, rng.standard_normal(len(t)))
    return n / np.std(n)


def drum(t, f, decay):
    # Skin pitch falls under the stick. The shell rings below the attack.
    phase = TAU * f * (t + .022 * (1 - np.exp(-t / .017)))
    x = np.sin(phase) * env(t, .002, decay)
    x += .36 * np.sin(phase * 1.562) * env(t, .002, decay * .66)
    x += .30 * noise(t, 98, 195) * env(t, .002, decay * .64)
    x += .10 * noise(t, 1700, 3800) * env(t, .0004, .013)
    return np.tanh(1.55 * x)


def metal(t, f):
    ring = np.zeros_like(t)
    for r, a in [(1, .68), (1.004, .23), (2.01, .27), (2.89, .2), (4.11, .15), (5.39, .07)]:
        ring += a * np.sin(TAU * f * r * t) * env(t, .0014, .41 / r ** .66)
    return ring + .07 * noise(t, 2500, 11000) * env(t, .001, .032)


def room(x, decay=.22, wet=.23, wide=False):
    t = time(decay * 4)
    ys = []
    for i in (0, 1):
        ir = noise(t, 150, 5200) * env(t, .03, decay)
        ir[:round(SR * (.024 + .009 * i))] = 0
        ir *= wet / np.linalg.norm(ir)
        y = signal.oaconvolve(x, ir)
        z = y[:len(x)]
        if wide:
            z[:len(y)-len(x)] += y[len(x):]
        ys.append(x + z)
    return np.array(ys).T


def put(out, x, at):
    start = round(SR * at)
    n = min(len(x), len(out) - start)
    out[start:start+n] += x[:n]
    if n < len(x):
        out[:len(x)-n] += x[n:]


def cue(name, x, peak=.75):
    x = room(x)
    x[-2400:] *= np.linspace(1, 0, 2400)[:, None]
    x *= peak / np.max(abs(x))
    sf.write(OUT / (name + '.wav'), x, SR, subtype='PCM_16')


def sounds():
    for i, semi in enumerate([0, 3, 7]):
        t = time(1.05)
        f = D * 2 ** (semi / 12)
        x = drum(t, f / 2, .155 - i * .017)
        x += .25 * metal(t, f * 2)
        # Air rises into the next number, finally breaks on the downbeat.
        a = np.clip(t / BEAT / 2, 0, 1)
        x += (.14 + .05 * i) * noise(t, 300, 2850) * a ** 5 * np.minimum(1., (1 - a) * 10)
        if i == 2:
            put(x, .39 * drum(time(.32), D * .5, .064), BEAT * 1.5)
        cue('count' + str(3-i), x, .72 + i * .045)
    for i, semis in enumerate([[0, 7], [3, 10], [7, 12, 15], [10, 12, 15, 19]]):
        t = time(.85)
        x = .27 * drum(t, D, .069)
        for k, semi in enumerate(semis):
            put(x, metal(time(.66), D * 4 * 2 ** (semi / 12)) * .45, .012 + k * .038)
        cue('chain' + str(i+1), x, .51)
    t = time(1.75)
    x = np.zeros_like(t)
    for k in range(2):
        for at, f, g in [(0, 66, 1), (.45, 54, .68)]:
            put(x, g * drum(time(.68), f, .105), BEAT * (k * 2 + at))
    x += .10 * noise(t, 150, 1450) * env(t, .24, .46)
    cue('danger', x, .88)

# Harmony follows the 64-bar form in bake.mjs, including its two breakdowns.
ROOTS = {'A': [0, 0, -4, -5, 0, 0, 3, 2], 'B': [-4, -4, -5, -5, 3, 3, 2, -5],
         'K': [0, 0, 0, 0, -4, -4, -5, -5]}


def bowed(f, beats):
    t = time((beats + .75) * BEAT)
    body = np.zeros_like(t)
    for shift in [-.010, -.004, 0., .003, .007]:
        phase = f * (t * (1 + shift) + .00032 * np.sin(TAU * 5.15 * t)) + rng.uniform()
        for h in range(1, 13):
            body += (1 + .45 * np.sin(h * 2.7)) * np.sin(TAU * h * phase) / h ** 1.28
    bow = noise(t, 800, 3500)
    gate = np.minimum(1., t / .018) * np.exp(-np.maximum(0, t - beats * BEAT) / .046)
    return np.tanh(body * .34 + bow * .023) * gate * (.68 + .55 * np.exp(-t / .05))


def rush():
    total = 4 * 64 * BEAT
    pulse = np.zeros(round(total * SR))
    strings = np.zeros_like(pulse)
    cymbal = noise(time(.75), 6800, 14500) * env(time(.75), .005, .142)
    for bar in range(64):
        root = ROOTS['AABAKABK'[bar//8]][bar % 8]
        f = D * 2 ** (root / 12)
        at = bar * 4 * BEAT
        for k in [0, 2]:
            put(pulse, .68 * drum(time(.69), 55, .12), at + BEAT*k)
            put(pulse, .32 * drum(time(.45), 72, .09), at + BEAT*(k+.48))
        if bar % 4 == 0:
            put(pulse, .15 * cymbal[::-1], at + total - .75 if bar == 0 else at - .75)
            put(pulse, .27 * cymbal, at)
        for eighth in range(8):
            pos = at + eighth * BEAT / 2
            stress = eighth in (0, 3, 6)
            freq = f * (2 if eighth in (3, 7) else 1)
            put(strings, (.49 if stress else .275) * bowed(freq, .32 if stress else .21), pos)
        # A higher sustained part answers the lower bow strokes.
        put(strings, .23 * bowed(2 * f, 2.92), at + BEAT)
        if bar % 8 in (3, 7):
            for i in range(8):
                put(pulse, (.08 + .04 * i) * drum(time(.32), D * 1.5, .045), at + (2 + .25 * i) * BEAT)
    song = room(strings, .35, .42, True) + pulse[:, None]
    song *= .064 / np.sqrt(np.mean(song ** 2))
    assert np.max(abs(song)) < 1.0
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(SR),
                    '-ac', '2', '-i', '-', '-c:a', 'libvorbis', '-q:a', '4',
                    str(OUT / 'rush.ogg')], input=song.astype('<f4').tobytes(), check=True)


if __name__ == '__main__':
    sounds()
    rush()
