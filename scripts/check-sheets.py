"""Check app-owned sheet chrome and ensure legacy e-ink flashing stays retired."""
import re
from pathlib import Path

app = Path(__file__).resolve().parents[1] / "EnjoyBook"
views = {p.stem: p.read_text() for p in app.rglob("*.swift")}
source = "\n".join(views.values())
for name, view in views.items():
    if ".presentationDetents(" in view:
        assert ".presentationDragIndicator(.hidden)" in view, name
assert ".presentationDragIndicator(.visible)" not in source
assert len(re.findall(r"\.sheet\(", source)) == source.count(".presentationDragIndicator(.hidden)")
for name in ("LoginView", "SettingsView"):
    assert re.search(r"Spacer\(\)\s+SheetCloseButton\s*\{ dismiss\(\) \}", views[name]), name
reader = views["ReaderView"]
assert re.search(r"ToolbarItem\(placement: \.topBarTrailing\)\s*\{\s*SheetCloseButton", reader)
assert re.search(r'ToolbarItem\(placement: \.topBarLeading\)\s*\{\s*Button\("保存"\)', reader)
for removed in ("inkRefresh", "InkRefresh", "墨水屏翻页刷新", "refreshInk(", ".blendMode(.difference)"):
    assert removed not in source, removed
print("Sheet controls, hidden drag indicators and flash-free e-ink verified")
