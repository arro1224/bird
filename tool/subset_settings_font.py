"""Rebuild the offline UI font with Python + fonttools 4.55.3.

Pass a directory containing NotoSansSC[wght].ttf and OFL.txt from
https://github.com/google/fonts/tree/main/ofl/notosanssc
Run again when adding UI labels. Other characters fall back to Android.
"""
import hashlib
from pathlib import Path
import sys

from fontTools import subset
from fontTools.ttLib import TTFont

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1])
font = source / "NotoSansSC[wght].ttf"
license_file = source / "OFL.txt"
for file, expected in [
    (font, "a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da"),
    (license_file, "1c05c68c34f9708415aada51f17e1b0092d2cea709bf4a94cd38114f9e73d7d9"),
]:
    if hashlib.sha256(file.read_bytes()).hexdigest() != expected:
        raise ValueError(f"Unexpected source file: {file}")

characters = set(range(0x20, 0x7F))
for module in ("settings", "history"):
    directory = root / "lib/bird_companion/features" / module
    for path in directory.rglob("*.dart"):
        characters.update(map(ord, path.read_text(encoding="utf-8")))
characters.update(map(ord, "，。；：！？、（）「」【】％·℃°…—～×→“”《》"))

out = root / "assets/bird_companion/settings/fonts"
out.mkdir(parents=True, exist_ok=True)
face = TTFont(font, recalcTimestamp=False)
options = subset.Options()
options.name_IDs = ["*"]
subsetter = subset.Subsetter(options=options)
subsetter.populate(unicodes=characters)
subsetter.subset(face)
face.save(out / "NotoSansSC-Settings.ttf")
notice = license_file.read_bytes().splitlines()
(out / "OFL.txt").write_bytes(b"\n".join(line.rstrip() for line in notice) + b"\n")
