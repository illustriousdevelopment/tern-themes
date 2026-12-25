#!/usr/bin/env python3
"""Fill images/ with the pictures the backdrop plugin rotates through.

    sync.py FOLDER      use every picture under FOLDER (searched through its subfolders)
    sync.py             use the folder given last time

Tern loads a plugin's pictures only from the plugin's own folder, so this links each picture
into images/ under a short name (a hard link: no extra disk space; a copy when the folder is on
another disk) and writes images/index.txt, the rotation order window.luau reads. The order is a
shuffle that stays the same from run to run. Then it reloads the plugin.

Tern paints nothing for a picture with a side over 4096 px. Where `sips` exists (macOS), a
picture with a side over LIMIT px is scaled down to it instead of linked.
"""
import hashlib
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
IMAGES = HERE / "images"
SOURCE_NOTE = HERE / ".source"  # the folder given last time; ignored by git
KINDS = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".tif", ".tiff"}
LIMIT = 2560  # larger than any pane; keeps a decoded picture near 25 MB at most


def sizes(paths):
    """Longest side of each picture in px, from `sips`; empty where there is no `sips`."""
    if not shutil.which("sips"):
        return {}
    longest = {}
    for start in range(0, len(paths), 200):
        chunk = [str(p) for p in paths[start : start + 200]]
        out = subprocess.run(
            ["sips", "-g", "pixelWidth", "-g", "pixelHeight", *chunk],
            capture_output=True, text=True, check=False,
        ).stdout
        current = None
        for line in out.splitlines():
            if not line.startswith(" "):
                current = line.strip()
            elif current and "pixel" in line:
                side = int(line.rsplit(":", 1)[1])
                longest[current] = max(longest.get(current, 0), side)
    return longest


def main():
    if len(sys.argv) > 2:
        sys.exit(__doc__)
    if len(sys.argv) == 2:
        source = Path(sys.argv[1]).expanduser().resolve()
    elif SOURCE_NOTE.exists():
        source = Path(SOURCE_NOTE.read_text().strip())
    else:
        sys.exit("sync.py: give the folder of pictures: sync.py FOLDER")
    if not source.is_dir():
        sys.exit(f"sync.py: {source} is not a folder")

    found = [p for p in source.rglob("*") if p.suffix.lower() in KINDS and p.is_file()]
    if not found:
        sys.exit(f"sync.py: no pictures under {source}")
    # A shuffle that does not change between runs: order by a hash of each picture's path.
    found.sort(key=lambda p: hashlib.sha1(str(p.relative_to(source)).encode()).hexdigest())
    longest = sizes(found)

    fresh = HERE / "images.new"
    shutil.rmtree(fresh, ignore_errors=True)
    fresh.mkdir()
    names, scaled = [], 0
    for number, picture in enumerate(found, 1):
        name = f"{number:04d}{picture.suffix.lower()}"
        target = fresh / name
        if longest.get(str(picture), 0) > LIMIT:
            subprocess.run(
                ["sips", "-Z", str(LIMIT), str(picture), "--out", str(target)],
                capture_output=True, check=True,
            )
            scaled += 1
        else:
            try:
                os.link(picture, target)
            except OSError:
                shutil.copyfile(picture, target)
        names.append(name)
    (fresh / "index.txt").write_text("\n".join(names) + "\n")

    old = HERE / "images.old"
    shutil.rmtree(old, ignore_errors=True)
    if IMAGES.exists():
        IMAGES.rename(old)
    fresh.rename(IMAGES)
    shutil.rmtree(old, ignore_errors=True)
    SOURCE_NOTE.write_text(f"{source}\n")

    print(f"{len(names)} pictures from {source}" + (f" ({scaled} scaled down)" if scaled else ""))
    if shutil.which("tern"):
        subprocess.run(["tern", "plugin", "reload", "backdrop"], check=False)


if __name__ == "__main__":
    main()
