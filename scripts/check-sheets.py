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

assert "shelfRecent" not in source
assert views["SettingsView"].count("NavigationLink { RecentReadingView() }") == 2
assert "NavigationLink { RecentReadingView() }" in views["LibraryView"]
# Only the existing material or a bare control can respond with a glass lens.
glass = views["Glacier"]
assert "highlight && kind == .control && !still" in glass
assert "glass.interactive(interactive && enabled && !still)" in glass
assert "highlight && kind != .surface" in glass
assert "configuration.isPressed && enabled" in glass
assert "down && !opaque && !ink" in glass
assert "still || ink ? nil" in glass
assert ".buttonStyle(.plain)" not in source
assert '.buttonStyle(.glacierSurface)' in views["HomeView"]
assert reader.count(r'.environment(\.inkButtons, paper.eink)') == 2
assert ".gesture(" not in glass and ".onTapGesture" not in glass
print("Glass press styles, single surfaces and low-motion controls verified")
assert ".id(store.tab)" not in source
assert ".scrollIndicators(.hidden)" in views["MainTabView"]
assert not re.search(r"shows(Vertical|Horizontal)ScrollIndicator = true", source)
assert reader.count("Slider(") == reader.count(".tint(paper.sliderTint)")
print("Standalone recent history, tab retention, glass buttons and reader sliders verified")

home = views["HomeView"]
assert re.findall(r'NavigationLink \{ [^\n]+? \} label: \{ shortcut\("([^"]+)"\) \}', home) == ["分类", "榜单", "书单", "作者"]
assert 'NavigationLink { CategoryList() } label: { shortcut("分类") }' in home
assert 'NavigationLink { CategoryBooks(category: category) }' in home
assert 'NavigationLink { CategoryBooks(category: "全部") }' in home
assert "store.browse(" not in home.split("struct CollectionList:")[0]
print("Home shortcuts push destinations and category browsing stays on the home stack")
