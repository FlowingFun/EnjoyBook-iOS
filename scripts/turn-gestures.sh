#!/bin/bash
# Only called inside the exported test project, never the app project.
set -euo pipefail
src=$1
udid=$2
ruby -rxcodeproj -e 'puts Xcodeproj::VERSION' || gem install xcodeproj --no-document --user-install
cp "$src/Tests/TurnGestures.swift" TurnGestures.swift
python3 - <<'PY'
from pathlib import Path
# Keep recent callback origins in the accessibility hierarchy on test failure.
p=Path('EnjoyBook/Components/PageView.swift')
s=p.read_text().replace('guard !selecting, stroke.origin == nil',r'''TurnTrace.add("drag \(Int(value.translation.width))/\(Int(width))")
                guard !selecting, stroke.origin == nil''')
s=s.replace('parent.turn(delta)',r'TurnTrace.add("tap \(delta)"); parent.turn(delta)')
s=s.replace('turn(delta)\n            })', 'TurnTrace.add("swipe"); turn(delta)\n            })')
p.write_text(s+'''
@MainActor enum TurnTrace {
    static var events = [String]()
    static func add(_ event: String) { events.append(event) }
}
''')
p=Path('EnjoyBook/Views/ReaderView.swift')
s=p.read_text()
pos=s.index('            Spacer()',s.index('private var pageFooter:'))
s=s[:pos]+r'''            .accessibilityValue(TurnTrace.events.suffix(8).joined(separator: ", "))
            .accessibilityIdentifier("leaf-\(ch == 0 ? page + 1 - pages.ranges.count : page + 1)")
''' + '\n'+s[pos:]
p.write_text(s)
PY
ruby -rxcodeproj - <<'RUBY'
project=Xcodeproj::Project.open('EnjoyBook.xcodeproj')
app=project.targets.first
target=project.new_target(:ui_test_bundle,'TurnGestures',:ios,'17.0')
target.add_dependency(app)
target.add_file_references([project.main_group.new_file('TurnGestures.swift')])
target.build_configurations.each do |c|
 c.build_settings.merge!({'PRODUCT_NAME'=>'TurnGestures','PRODUCT_MODULE_NAME'=>'TurnGestures','PRODUCT_BUNDLE_IDENTIFIER'=>'app.enjoybook.ui','SWIFT_VERSION'=>'5.0','TEST_TARGET_NAME'=>'EnjoyBook','GENERATE_INFOPLIST_FILE'=>'YES','INFOPLIST_FILE'=>'','ASSETCATALOG_COMPILER_APPICON_NAME'=>''})
end
project.save
scheme=Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(target)
scheme.set_launch_target(app)
scheme.save_as('EnjoyBook.xcodeproj','TurnGestures',true)
RUBY
status=0
xcodebuild -project EnjoyBook.xcodeproj -scheme TurnGestures -configuration Release -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO -derivedDataPath DerivedData -resultBundlePath Turns.xcresult test > gestures.log 2>&1 || status=$?
grep -E 'error:|Test Case|failed|passed|Warning:|Wrong relative|Tap |Press ' gestures.log |cut -c1-220|tail -30 || true
if [[ "$status" != 0 ]]; then
    tail -25 gestures.log |cut -c1-200
    xcrun xcresulttool export attachments --path Turns.xcresult --output-path "$src/build/reader-turns/gestures" || true
fi
exit "$status"
