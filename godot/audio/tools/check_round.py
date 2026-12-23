"""Verify cue timing and levels against the deterministic recorded round."""
import argparse
from pathlib import Path
import re
import subprocess
import numpy as np
from scipy import signal

HERE = Path(__file__).resolve().parent
RATE = 12000


def mono(path):
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", str(path),
                                   "-vn", "-ar", str(RATE), "-ac", "1", "-f", "f32le", "-"])
    return np.frombuffer(raw, "<f4").astype(np.float64)


def true_peak(path):
    result = subprocess.run(["ffmpeg", "-hide_banner", "-nostdin", "-xerror", "-i", str(path),
                             "-vn", "-af", "ebur128=peak=true:framelog=verbose", "-f", "null", "-"],
                            capture_output=True, text=True, check=True)
    found = re.search(r"Peak:\s+([-+.\d]+) dBFS", result.stderr)
    if found is None:
        raise ValueError(f"Missing true peak for {path.name}")
    return float(found[1])


def locate(mix, name, low, high):
    ref = mono(HERE.parent / "cues" / (name + ".wav"))[:int(RATE * 0.72)]
    start = int(low * RATE)
    track = mix[start:int(high * RATE) + len(ref)]
    corr = signal.correlate(track, ref, mode="valid", method="fft")
    at = int(np.argmax(corr))
    window = track[at:at+len(ref)]
    quality = corr[at] / max(1e-12, np.linalg.norm(ref) * np.linalg.norm(window))
    time = (at + start) / RATE
    print(f"{name:<14} {time:7.4f} s   match {quality:.3f}")
    return time, quality


def check(path):
    print(path.name)
    mix = mono(path)
    timing = {}
    issues = []
    peak = true_peak(path)
    print(f"true peak {peak:.1f} dBTP")
    if peak >= 0:
        issues.append("possible clipping after decoding")
    if abs(len(mix) / RATE - 40.0) > .040:
        issues.append("duration")
    for name, lo, hi in [("vo_three", 3, 4), ("vo_two", 3.9, 4.7), ("vo_one", 4.6, 5.3),
                         ("vo_fight", 5.3, 6.3), ("taiko", 5.3, 6.3), ("chain1", 9.6, 10.1),
                         ("chain2", 10.1, 10.6), ("chain3", 10.7, 11.4), ("danger", 15, 32),
                         ("bronze", 32, 38), ("vo_ko", 32, 38)]:
        time, quality = locate(mix, name, lo, hi)
        if quality < 0.10:
            issues.append(name + " weak or missing")
        timing[name] = time
    calls = [timing["vo_" + s] for s in ("three", "two", "one", "fight")]
    if abs(calls[0] - 3.4) > .09 or any(abs(d - .75) > .04 for d in np.diff(calls)):
        issues.append("count rhythm or start")
    if abs(timing["taiko"] - calls[-1]) > .035:
        issues.append("fight drum alignment")
    # First 8-hit string. The three distinct cues coincide with the HUD counters.
    for cue, expected in (("chain1", 9.96), ("chain2", 10.35), ("chain3", 11.10)):
        if abs(timing[cue] - expected) > .06:
            issues.append(cue + " timing")
    if abs(timing["danger"] - 22.63) > .08:
        issues.append("low health cue timing")
    if abs(timing["bronze"] - 35.78) > .08:
        issues.append("knockout gong timing")
    if abs(timing["vo_ko"] - timing["bronze"] - .16) > .04:
        issues.append("knockout alignment")
    return issues


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("round", nargs="+", type=Path)
    problems = []
    for clip in parser.parse_args().round:
        problems += [clip.name + " " + msg for msg in check(clip)]
    if problems:
        raise SystemExit("\n".join(problems))
