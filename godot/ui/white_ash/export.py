#!/usr/bin/env python3
"""Record live White Ash screens with Godot Movie Maker and encode them with ffmpeg."""
import argparse
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENGINE = ROOT.parent / "godot-engine/Godot.app/Contents/MacOS/Godot"
FPS = 60
TITLES = {"menu": "menu", "idle": "menu-idle", "heroes": "heroes", "showcase": "White-Ash", "hud": "fight"}
FRAMES = {"menu": 480, "idle": 480, "heroes": 840, "showcase": 1410, "hud": 2400}
GIF = ("[0:v]fps=16,scale=800:450:flags=lanczos,split[gif][pal];"
       "[pal]palettegen=stats_mode=full:reserve_transparent=1[p];"
       "[gif][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle")


def capture(shot, folder, godot):
    avi = folder / (shot + ".avi")
    rgb = folder / (shot + ".rgb")
    options = ["size=1920x1080", "shot=" + shot, "take=" + folder.name, "sound=1",
               "limit=90", "script=res://ui/white_ash/capture.gd"]
    if shot in {"menu", "idle", "heroes"}:
        options.append("only=ui,game,audio")
    process = subprocess.run(
        [godot, "--audio-driver", "Dummy", "--path", str(ROOT), "--position", "80,140",
         "--resolution", "320x180", "--fixed-fps", str(FPS), "--disable-vsync",
         "--write-movie", str(avi), "--", *options],
        cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=900)
    log = process.stdout
    total = re.search(r"(?m)^(\d+) frames at 60 FPS", log)
    if process.returncode or not total or "LAB DONE 0" not in log or "ERROR:" in log:
        raise RuntimeError(log)
    for line in log.splitlines():
        if line.startswith(("Fight ", "Frame ", "Portrait ")):
            print(line)
    count = FRAMES[shot]
    if rgb.stat().st_size != count * 1920 * 1080 * 3:
        raise RuntimeError("Incomplete frame stream for " + shot)
    # Core drains three frames. Movie Maker also records the exit frame.
    # Everything before the first RGB frame is engine, audio and GI warm-up.
    skip = int(total[1]) - count - 4
    if skip < 0:
        raise RuntimeError("Movie Maker timeline is too short")
    print(f"{shot} • {count} frames • audio offset {skip} frames", flush=True)
    return avi, rgb, skip


def export_round(avi, skip, duration, folder, output):
    # The in-game mix from the same Movie Maker frames as the video.
    wav = folder / "Round.wav"
    mp3 = folder / "Round.mp3"
    count = folder / "Count-in.wav"
    ff = ["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-n"]
    subprocess.run(ff + ["-ss", f"{skip / FPS:.6f}", "-i", avi, "-vn", "-t", str(duration),
                         "-af", f"afade=t=in:d=0.07,afade=t=out:st={duration - 0.22:.3f}:d=0.22",
                         "-ar", "48000", "-c:a", "pcm_s16le", wav], check=True)
    subprocess.run(ff + ["-i", wav, "-codec:a", "libmp3lame", "-q:a", "2", mp3], check=True)
    subprocess.run(ff + ["-ss", "3.10", "-i", wav, "-t", "4.15",
                         "-af", "afade=t=in:d=0.07,afade=t=out:st=3.95:d=0.2",
                         "-c:a", "pcm_s16le", count], check=True)
    for path in (wav, mp3, count):
        subprocess.run(ff + ["-i", path, "-f", "null", "-"], check=True)
        shutil.move(path, output / path.name)


def encode(shot, folder, output, godot):
    avi, rgb, skip = capture(shot, folder, godot)
    duration = FRAMES[shot] / FPS
    base = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo",
            "-video_size", "1920x1080", "-framerate", str(FPS), "-pix_fmt", "rgb24", "-i", rgb]
    audio = ["-an"]
    if shot != "idle":
        fades = f"afade=t=in:d=0.07,afade=t=out:st={duration - 0.22:.3f}:d=0.22"
        # Leave room for AAC overshoot on the loudest strikes in the full round.
        if shot == "hud":
            fades += ",aformat=sample_fmts=s16,volume=-2dB"
        audio = ["-ss", f"{skip / FPS:.6f}", "-i", avi, "-map", "0:v", "-map", "1:a",
                 "-af", fades,
                 "-c:a", "aac", "-b:a", "192k"]
    crf = {"menu": 15, "idle": 15, "heroes": 16}.get(shot, 18)
    name = TITLES[shot] + ".mp4"
    subprocess.run(base + audio + ["-t", str(duration), "-vf",
                   "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
                   "-c:v", "libx264", "-crf", str(crf), "-preset", "medium",
                   "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                   "-movflags", "+faststart", folder / name], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", folder / name,
                    "-f", "null", "-"], check=True)
    if shot == "hud":
        export_round(avi, skip, duration, folder, output)
    shutil.move(folder / name, output / name)
    if shot in ("idle", "menu"):
        gif = "menu-idle.gif" if shot == "idle" else "menu-loop.gif"
        subprocess.run(base + ["-filter_complex", GIF, "-gifflags", "+transdiff", "-loop", "0",
                               folder / gif], check=True)
        shutil.move(folder / gif, output / gif)
    if shot == "menu":
        shutil.copyfile(folder / "menu.png", output / "menu.png")
    print(output / name, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("shots", choices=[*TITLES, "all"], nargs="+")
    parser.add_argument("--output", type=Path, default=ROOT.parent / "output/white-ash")
    args = parser.parse_args()
    godot = os.environ.get("GODOT") or (str(ENGINE) if ENGINE.exists() else shutil.which("godot"))
    if not godot or not shutil.which("ffmpeg"):
        parser.error("Set GODOT to the engine executable and put ffmpeg on PATH")
    args.output.mkdir(exist_ok=True, parents=True)
    scratch = ROOT / ".snaps/white-ash"
    scratch.mkdir(exist_ok=True, parents=True)
    for shot in TITLES if "all" in args.shots else args.shots:
        with tempfile.TemporaryDirectory(dir=scratch) as folder:
            encode(shot, Path(folder), args.output, godot)


if __name__ == "__main__":
    main()
