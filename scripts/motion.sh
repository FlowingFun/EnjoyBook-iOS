#!/bin/bash
# Compare two release builds with the same simulator, synthetic library and frame clock.
set -euo pipefail
cd "$(dirname "$0")/.."
src=$PWD
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"];print(next(i["udid"] for k in sorted(d,reverse=True) if "iOS" in k for i in d[k] if i["name"].startswith("iPhone") and "Pro Max" not in i["name"]))')
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b
for version in base candidate; do
    ref=HEAD
    if [[ "$version" == base ]]; then ref="${1:-HEAD^}"; fi
    echo "$version $(git rev-parse --short "$ref")"
    mkdir "$out/$version"
    git archive "$ref" EnjoyBook EnjoyBook.xcodeproj | tar -x -C "$out/$version"
    cd "$out/$version"
    cp "$src/Tests/Motion.swift" EnjoyBook/EnjoyBookApp.swift
    sed -i '' 's/URLSession.shared.data(from: url)/CoverFixture.fetch(url)/' EnjoyBook/Components/CoverImage.swift
    sed -i '' 's/try await client.fetch("state", method: "PUT", body: body)/Revision(rev: base.rev + 1)/' EnjoyBook/Core/AccountStore.swift
    cat >> EnjoyBook/Core/AccountStore.swift <<'SWIFT'
extension AccountStore {
    func setupMotion() {
        client = try! APIClient("https://example.org")
        let books = (1...1282).map { n in
            Book(i: String(n), t: "阅读样本第" + String(n) + "册", a: "示例作者", cat: "中国文学", sub: "散文", summary: nil,
                 edition: nil, lang: "zh", tags: nil, rank: n, pages: nil, added: n, n: 20000, revision: nil, previousPages: nil)
        }
        let rows = books.prefix(12).map { CollectionInfo.Entry(i: $0.i) }
        let lists = (1...6).map { i in
            CollectionInfo(slug: "topic-" + String(i), title: "短篇", kind: "topic", subtitle: "阅读样本", items: rows)
        }
        catalog = Catalog(books: books, collections: lists)
        state.shelf = (1...42).map { String($0) }
        account = Account(uid: 1, name: "读者", role: "reader", rev: 0, state: state)
    }
}
SWIFT
    sed -i '' 's/await load(request)/await measureTurns()/;s/try await ChapterSource.fetch(index, book: book, api: api, initial: initial)/Self.motionSource(index)/' EnjoyBook/Views/ReaderView.swift
    cat >> EnjoyBook/Views/ReaderView.swift <<'SWIFT'
extension ReaderView {
    nonisolated private static func motionSource(_ index: Int) -> ChapterSource {
        let lines = Array(repeating: "天亮了，海风从半开的窗户里吹进来。船渐渐驶出港湾，空气里带着海盐的气息。", count: 26)
        return ChapterSource(chapter: Chapter(ch: index, heading: "清晨的海岸", body: lines, images: nil))
    }

    private func measureTurns() async {
        let probe = FrameProbe.shared
        while size.width < 60 || size.height < 60 { try? await Task.sleep(for: .milliseconds(20)) }
        toc = (0..<16).map { ChapterInfo(heading: "清晨", label: "清晨", offset: $0 * 900, n: 900, toc: nil, bodyStart: nil) }
        let result = try! await prepare(0, metrics)
        display(result, at: 0, anchor: 0, pageTurn: false)
        focus = true
        prefetch()
        try? await Task.sleep(for: .seconds(1))
        await probe.begin()
        var crossings = 0
        for i in 0..<18 {
            let before = (ch, page)
            turn(i < 12 ? 1 : -1)
            try? await Task.sleep(for: .milliseconds(300))
            precondition(i < 12 ? (ch, page) > before : (ch, page) < before, "Turn did not advance as requested")
            if ch != before.0 { crossings += 1 }
        }
        probe.end("pages")
        precondition(crossings > 0)
        probe.results["crossings"] = [Double(crossings)]
        probe.save()
    }
}
SWIFT
    xcodebuild -quiet -project EnjoyBook.xcodeproj -scheme EnjoyBook -configuration Release -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData PRODUCT_BUNDLE_IDENTIFIER=app.enjoybook.motion build
    cd "$src"
done
# Alternate run order to reduce first-launch bias.
for round in base1 candidate1 candidate2 base2 base3 candidate3; do
    version=${round%?}
    xcrun simctl uninstall "$udid" app.enjoybook.motion 2>/dev/null || true
    xcrun simctl install "$udid" "$out/$version/DerivedData/Build/Products/Release-iphonesimulator/EnjoyBook.app"
    container=$(xcrun simctl get_app_container "$udid" app.enjoybook.motion data)
    # FrontBoard registration can trail successful simctl installation.
    for delay in 1 2 3 4; do
        sleep "$delay"
        if xcrun simctl launch "$udid" app.enjoybook.motion; then break; fi
        if test "$delay" = 4; then exit 1; fi
    done
    for attempt in {1..72}; do
        if test -f "$container/Documents/motion.json"; then break; fi
        sleep 1
    done
    cp "$container/Documents/motion.json" "$out/$round.json"
    python3 - "$out/$round.json" <<'PY'
import json, sys
r=json.load(open(sys.argv[1]))
print('round',sys.argv[1].split('/')[-1],{k:[len(v),sum(x>25 for x in v),round(max(v),2)] for k,v in r.items()})
PY
    xcrun simctl terminate "$udid" app.enjoybook.motion
done
python3 - "$out" <<'PY'
import json, pathlib, sys, math
for variant in ['base','candidate']:
    rows=[json.loads(f.read_text()) for f in sorted(pathlib.Path(sys.argv[1]).glob(variant+'*.json'))]
    print('motion', variant, 'scrollDrift', [r['scrollDrift'] for r in rows])
    assert all(r['scrollDrift'][0] < 1 for r in rows), 'Library lost scroll position'
    print('motion',variant,'crossings',[r['crossings'] for r in rows])
    for key in ['startup','firstTabs','tabs','grid','pages']:
        times=sorted(x for row in rows for x in row[key])
        print('rounds',variant,key,[(len(r[key]),sum(x>25 for x in r[key]),round(max(r[key]),2)) for r in rows])
        missed=sum(max(0, round(t*60/1000)-1) for t in times)
        print('motion',variant,key,'estimatedMisses',missed,'missPct',round(100*missed/(len(times)+missed),2),
              'p99',round(times[math.ceil(len(times)*.99)-1],2),'samples',len(times),'p95',round(times[math.ceil(len(times)*.95)-1],2),
              'max',round(max(times),2),'over25ms',sum(t>25 for t in times),'over50ms',sum(t>50 for t in times))
PY
