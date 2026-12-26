#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/simulator"
mkdir -p "$out/screens"
cp -R EnjoyBook EnjoyBook.xcodeproj "$out/"
cd "$out"
# Synthetic metadata only. The gallery target never connects to a service.
cat >> EnjoyBook/Core/AccountStore.swift <<'SWIFT'

extension AccountStore {
    func preview(_ page: String) {
        let books = (1...15).map { i in
            Book(i: String(i), t: "阅读样本第" + String(i) + "册", a: "示例作者", cat: "中国文学", sub: "散文随笔", summary: nil, edition: nil, lang: "zh", tags: nil, rank: i, pages: nil, added: i, n: 2000, revision: nil, previousPages: nil)
        }
        let rows = books.map { CollectionInfo.Entry(i: $0.i) }
        catalog = Catalog(books: books, collections: [
            CollectionInfo(slug: "top100", title: "总榜", kind: "chart", subtitle: "示例榜单", items: rows),
            CollectionInfo(slug: "demo", title: "五大名家书房", kind: "topic", subtitle: "阅读样本与多行说明排版预览", items: rows)
        ])
        if page == "library" { tab = 1 }
        if page == "profile" || page == "shelf" {
            account = Account(uid: 1, name: "读者", role: "reader", rev: 0, state: state)
            state.shelf = ["1","2","3"]
            tab = page == "profile" ? 3 : 2
        }
        if page == "login" { login = true }
    }
}
SWIFT
sed -n '/^private struct LaunchView:/,$p' EnjoyBook/EnjoyBookApp.swift > launch.swift
cat > EnjoyBook/EnjoyBookApp.swift <<'SWIFT'
import SwiftUI
import UIKit
@main struct Gallery: App {
    @State private var store = AccountStore()
    var body: some Scene {
        WindowGroup {
            let page = ProcessInfo.processInfo.environment["SCREEN"] ?? "home"
            if page == "launch" {
                LaunchView().ignoresSafeArea()
            } else {
                MainTabView().environment(store).tint(Glacier.action).preferredColorScheme(.light)
                    .task { store.preview(page) }
            }
        }
    }
}
SWIFT
cat launch.swift >> EnjoyBook/EnjoyBookApp.swift
udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"];print(next(i["udid"] for k in sorted(d,reverse=True) if "iOS" in k for i in d[k] if i["name"].startswith("iPhone")))')
xcrun simctl boot "$udid"
xcodebuild -quiet -project EnjoyBook.xcodeproj -scheme EnjoyBook -configuration Debug -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData ENJOYBOOK_API_BASE_URL=https://example.org/enjoy-book build
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyBook.app
for page in home login library shelf profile launch; do
    SIMCTL_CHILD_SCREEN="$page" xcrun simctl launch --terminate-running-process "$udid" app.enjoybook.ios
    sleep 6
    xcrun simctl io "$udid" screenshot "screens/$page.png"
    xcrun simctl terminate "$udid" app.enjoybook.ios
done
