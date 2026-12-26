"""Keep the display name, launch storyboard and packaged glyphs consistent."""
import json
import plistlib
import re
import xml.etree.ElementTree as ET
from pathlib import Path

app = Path("EnjoyBook")
info = plistlib.loads((app / "Info.plist").read_bytes())
assert info["CFBundleDisplayName"] == "海盐阅读"
launch = app / (info["UILaunchStoryboardName"] + ".storyboard")
labels = ET.parse(launch).findall(".//label")
assert [label.attrib["text"] for label in labels] == ["海盐阅读", "让阅读多点滋味"]
assert float(labels[1].find("fontDescription").attrib["pointSize"]) < 16
assets = app / "Assets.xcassets"
icons = {"book-open", "library", "user-round", "layout-grid"}
icons |= {icon + "-selected" for icon in icons}
for p in app.rglob("*.swift"):
    icons.update(re.findall(r'(?:(?:Glyph|tool|field|row)[(]"|"eb-)([a-z0-9-]+)"', p.read_text()))
for name in icons:
    folder = assets / ("eb-" + name + ".imageset")
    meta = json.loads((folder / "Contents.json").read_text())
    assert meta["properties"]["template-rendering-intent"] == "template"
    ET.parse(folder / meta["images"][0]["filename"])
print("Launch screen and", len(icons), "icon references verified")
