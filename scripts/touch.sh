#!/bin/bash
set -euo pipefail
ruby -rxcodeproj -e 'puts Xcodeproj::VERSION' || gem install xcodeproj --no-document --user-install
sed '/^xcodebuild /,$d' scripts/simulator.sh > scripts/touch-fixture.sh
source scripts/touch-fixture.sh
sed -i '' 's/\.focused(\$searchingText)/.accessibilityIdentifier("readerSearchField").focused($searchingText)/g' EnjoyBook/Views/ReaderView.swift
cat > ReaderTap.swift <<'SWIFT'
import XCTest

class ReaderTap: XCTestCase {
    @MainActor func testOutsideFields() {
        for screen in ["login", "readSearch", "readTOC", "library"] {
            let app = XCUIApplication()
            app.launchEnvironment["SCREEN"] = screen
            app.launch()
            let field = screen.hasPrefix("read") ? app.textFields["readerSearchField"].firstMatch : app.textFields.firstMatch
            guard field.waitForExistence(timeout: 32) else { XCTFail(screen); continue }
            sleep(2)
            field.tap()
            guard app.keyboards.firstMatch.waitForExistence(timeout: 6) else { XCTFail(screen + " keyboard"); continue }
            sleep(1)
            if screen == "login" {
                app.staticTexts["欢迎回来"].firstMatch.tap()
            } else if screen == "library" {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.47,dy: 0.15)).tap()
            } else {
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.5,dy: 0.5)).withOffset(CGVector(dx: 0,dy: -48)).tap()
            }
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "keyboard-" + screen
            shot.lifetime = .keepAlways
            add(shot)
            XCTAssertFalse(app.keyboards.firstMatch.exists, screen)
            XCTAssertTrue(field.exists, screen)
            if screen == "library" {
                field.tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
                field.tap()
                sleep(1)
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.47,dy: 0.15)).tap()
                sleep(1)
                XCTAssertFalse(app.menuItems.firstMatch.exists)
            }
            app.terminate()
        }
    }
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
 c.build_settings.merge!({'PRODUCT_NAME'=>'ReaderTap','PRODUCT_MODULE_NAME'=>'ReaderTap','PRODUCT_BUNDLE_IDENTIFIER'=>'app.enjoybook.ui','SWIFT_VERSION'=>'5.0','TEST_TARGET_NAME'=>'EnjoyBook','GENERATE_INFOPLIST_FILE'=>'YES','INFOPLIST_FILE'=>'','ASSETCATALOG_COMPILER_APPICON_NAME'=>''})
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
grep -E 'error:|note: Target|Test Case|failed|passed|Warning:' tap.log |cut -c1-255|tail -25
xcrun xcresulttool export attachments --path Tap.xcresult --output-path "$PWD/attachments" && cp -R attachments/. screens/ || true
exit "$result"
