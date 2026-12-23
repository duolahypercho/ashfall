"""Make a portable media gallery after the Godot captures have been verified."""
from pathlib import Path, PurePosixPath
from urllib.parse import unquote
import re
import zipfile

PROJECT = Path(__file__).resolve().parents[2]
OUT = PROJECT.parent / "output"
SITE = OUT / "white-ash"
STYLE = OUT / "ashfall-aaa"
ROOT = "White Ash/"
FINAL = OUT / "White-Ash-Preview.zip"
TMP = FINAL.with_suffix(".zip.partial")
ASSETS = [
    "menu.mp4", "menu-loop.gif", "menu-idle.mp4", "menu-idle.gif", "menu.png",
    "hud.png", "hero-select.png", "countdown.png", "heroes.mp4", "White-Ash.mp4",
    "fight.mp4", "Round.wav", "Round.mp3", "Last-Stand.wav", "Count-in.wav",
    "studio.css", "studio.js", "score-data.js", "portraits.zip",
]


def verify(path):
    with zipfile.ZipFile(path) as bundle:
        names = set(bundle.namelist())
        assert len(names) == len(bundle.namelist())
        assert bundle.testzip() is None
        links = 0
        for name in names:
            if not name.endswith((".html", ".md", "studio.js")):
                continue
            source = bundle.read(name).decode()
            if name.endswith(".html"):
                refs = re.findall(r'(?:src|href)="([^"]+)"', source)
            elif name.endswith(".js"):
                refs = re.findall(r"""['"]([^\s'"]+\.(?:mp4|gif|js|wav|png))['"]""", source)
            else:
                refs = re.findall(r"\]\(([^)]+)\)", source)
            for ref in refs:
                target = str(PurePosixPath(name).parent / unquote(ref))
                if target not in names:
                    raise ValueError(f"Missing {target} linked by {name}")
                links += 1
        print(f"Verified {len(names)} files and {links} links, {path.stat().st_size/1048576:.1f} MiB")


def main():
    site = (SITE / "index.html").read_text()
    site = site.replace("../../godot/ui/white_ash/portraits/", "portraits/")
    site = site.replace("../ashfall-aaa/index.html", "concepts/index.html")
    site = site.replace('href="performance.md">Frame times', 'href="menu.mp4">Menu tour')
    site = site.replace("../../godot/audio/tools/White-Ash.md", "Sound%20guide.txt")
    art = (SITE / "artwork.md").read_text().replace("../../godot/ui/white_ash/", "")
    art = re.sub(r"^\[Model reference\]\(.*\)\n", "", art, flags=re.MULTILINE)
    guide = (PROJECT / "audio/tools/White-Ash.md").read_text()
    guide = guide[guide.index("* In standard rounds"):guide.index("## Fight and knockout accents")]
    guide = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", guide)
    intro = """ASHFALL   /   WHITE ASH

Extract the whole folder, then open index.html in a browser.
The preview works offline. Choose Fight for a recorded round or Menu to match for the controls and countdown.

Try the Combo chapter to hear the third, fifth and eighth hits.
Select Play score, then lower health to 50%, 25% and 5% to hear the arrangement change.
Open any portrait for the full-size PNG. Four concepts shows the original menu and HUD designs.

These are recorded game clips and an interactive music preview. The Godot game runs separately.
For direct playback open fight.mp4 or Round.mp3.
"""
    files = {name: SITE / name for name in ASSETS}
    files["faceoff.png"] = PROJECT / "ui/white_ash/faceoff.png"
    for img in sorted((PROJECT / "ui/white_ash/portraits").glob("*.png")):
        files["portraits/" + img.name] = img
    assert sum(name.startswith("portraits/") for name in files) == 10
    for name in ["index.html", "prompts.md"] + [f.name for f in sorted(STYLE.glob("*.png"))]:
        files["concepts/" + name] = STYLE / name
    # Include media and the standalone player. Keep diagnostics and source project files outside the archive.
    with zipfile.ZipFile(TMP, mode="x") as bundle:
        bundle.writestr(ROOT + "Read me.txt", intro)
        bundle.writestr(ROOT + "index.html", site)
        bundle.writestr(ROOT + "artwork.md", art)
        bundle.writestr(ROOT + "Sound guide.txt", "ASHFALL   /   LAST STAND\n\n" + guide)
        for name, path in files.items():
            bundle.write(path, ROOT + name)
    verify(TMP)
    TMP.replace(FINAL)
    print(FINAL)


if __name__ == "__main__":
    main()
