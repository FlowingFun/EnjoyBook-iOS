#!/bin/bash
set -euo pipefail
ruby -rxcodeproj -e 'puts Xcodeproj::VERSION' || gem install xcodeproj --no-document --user-install
sed '/^xcodebuild /,$d' scripts/simulator.sh > scripts/touch-fixture.sh
source scripts/touch-fixture.sh
cat > ReaderTap.swift <<'SWIFT'
import XCTest

class ReaderTap: XCTestCase {
    @MainActor func testOutside() {
        let app = XCUIApplication()
        app.launchEnvironment["SCREEN"] = "readMenu"
        app.launch()
        let title = app.buttons["返回"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 35))
        sleep(4)
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        let menu = app.descendants(matching: .any).matching(identifier: "搜全书").firstMatch
        for (index, x) in [0.82, 0.018].enumerated() {
            point(0.38,0.325).press(forDuration: 0.85)
            let exists = menu.waitForExistence(timeout: 6)
            let first = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            first.name = "selected-\(index)"
            first.lifetime = .keepAlways
            add(first)
            XCTAssertTrue(exists)
            point(x,0.71).tap()
            sleep(1)
            let second = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            second.name = "dismissed-\(index)"
            second.lifetime = .keepAlways
            add(second)
            XCTAssertFalse(menu.exists)
            XCTAssertTrue(title.exists)
            XCTAssertTrue(app.staticTexts["第一章　清晨的海岸"].firstMatch.exists)
        }
    }
}
SWIFT
ruby -rxcodeproj - <<'RUBY'
project=Xcodeproj::Project.open('EnjoyBook.xcodeproj')
app=project.targets.first
target=project.new_target(:ui_test_bundle,'ReaderTap',:ios,'17.0')
target.add_dependency(app)
target.add_file_references([project.main_group.new_file('ReaderTap.swift')])
target.build_configurations.each do |c|
 c.build_settings.merge!({'PRODUCT_BUNDLE_IDENTIFIER'=>'app.enjoybook.ui','SWIFT_VERSION'=>'5.0','TEST_TARGET_NAME'=>'EnjoyBook','GENERATE_INFOPLIST_FILE'=>'YES','INFOPLIST_FILE'=>'','ASSETCATALOG_COMPILER_APPICON_NAME'=>''})
end
project.save
scheme=Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_test_target(target)
scheme.set_launch_target(app)
scheme.save_as('EnjoyBook.xcodeproj','ReaderTap',true)
RUBY
result=0
xcodebuild -project EnjoyBook.xcodeproj -scheme ReaderTap -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO -derivedDataPath DerivedData -resultBundlePath Tap.xcresult ENJOYBOOK_API_BASE_URL=https://example.org/enjoy-book test > tap.log 2>&1 || result=$?
grep -E 'error:|Test Case|failed|passed|Warning:' tap.log |cut -c1-255|tail -25
xcrun xcresulttool export attachments --path Tap.xcresult --output-path "$PWD/screens" || true
exit "$result"
