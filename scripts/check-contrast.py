"""Check sRGB contrast for app text and all reader papers, including the running header."""
from pathlib import Path
import re

app = Path(__file__).resolve().parents[1] / "EnjoyBook"
glacier = (app / "Components/Glacier.swift").read_text()
pages = (app / "Components/PageView.swift").read_text()
profile = (app / "Views/SettingsView.swift").read_text()


def rgb(value):
    return tuple(int(value[i:i+2], 16) / 255 for i in (0, 2, 4))


def blend(a, b, alpha):
    return tuple(x * alpha + y * (1 - alpha) for x, y in zip(a, b))


def luminance(color):
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in color]
    return sum(c * w for c, w in zip(linear, (0.2126, 0.7152, 0.0722)))


results = []


def check(label, fg, bg):
    a, b = sorted((luminance(fg), luminance(bg)))
    results.append(((b + 0.05) / (a + 0.05), label))


color = r"0x([0-9a-fA-F]{6})"
palette = {key: rgb(value) for key, value in re.findall(
    r"static let (\w+) = Color\(rgb: " + color + r"\)", glacier)}
surfaces = re.findall(color, glacier.split("static let background = LinearGradient")[1].split("]")[0])
assert len(surfaces) >= 3
for role in ("action", "ink", "title", "body", "muted", "detail", "nav", "error"):
    for bg in [*surfaces, "FFFFFF", "E9F2FC", "DDEEFF"]:
        check(f"{role} on {bg}", palette[role], rgb(bg))
for role in ("action", "body", "nav"):
    check(f"{role} on selected control", palette[role], rgb("D2E6FF"))
for bg in ("E4F4FB", "B7DAF1"):
    check("cover title", palette["title"], rgb(bg))

papers = re.findall(r'\("([^"]+)", ' + ", ".join([color] * 3) + r"\)", pages)
assert len(papers) == 8
running_alpha = float(re.search(r"var runningInk: .*?\.opacity\(([0-9.]+)\)", pages)[1])
ink_running = rgb(re.search(r"var runningInk: .*?rgb: " + color, pages)[1])
night = re.search(r"var night: Bool \{ ([^}]+) \}", pages)[1]
night_indices = {int(i) for i in re.findall(r"index == (\d+)", night)}
reader = (app / "Views/ReaderView.swift").read_text()
assert "paper.night ? .dark : .light" in reader
assert ".preferredColorScheme(panelScheme)" in reader
assert ".toolbarColorScheme(panelScheme, for: .navigationBar)" in reader
for index, (name, paper, ink, controls) in enumerate(papers):
    bg = rgb(paper)
    check(name + " body", rgb(ink), bg)
    check(name + " controls", rgb(controls), bg)
    header = ink_running if name == "墨水屏" else blend(rgb(ink), bg, running_alpha)
    check(name + " header", header, bg)
    # A UIKit label must use the same appearance as the selected paper.
    check(name + " system label", rgb("FFFFFF" if index in night_indices else "000000"), bg)
avatars = re.findall(r'\("\w+","([^"]+)",' + ",".join([color] * 3) + r"\)", profile)
assert len(avatars) == 6
for name, start, end, text in avatars:
    for bg in (start, end):
        check(name + " avatar", rgb(text), rgb(bg))

failures = [f"{label} {ratio:.2f}" for ratio, label in results if ratio < 4.5]
if failures:
    raise SystemExit("Contrast below 4.5\n" + "\n".join(failures))
minimum, name = min(results)
print(f"{len(results)} contrast pairs verified. Minimum {minimum:.2f} ({name})")
