#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/simulator"
rm -rf "$out"
mkdir -p "$out/screens"
cp -R EnjoyBook EnjoyBook.xcodeproj "$out/"
cd "$out"
# Freeze the held state in simulator copies only. Native Glass still requires
# a physical pointer, so this validates the custom highlight and fallback.
sed -i '' 's/let down = configuration.isPressed \&\& enabled/let down = (configuration.isPressed || ProcessInfo.processInfo.environment["SCREEN"]?.hasSuffix("Held") == true) \&\& enabled/' EnjoyBook/Components/Glacier.swift
# Suppress persistence and network scheduling for the in-memory excerpt test.
sed -i '' '/^        update(&state)/a\
        if ProcessInfo.processInfo.environment["SCREEN"] == "readExcerpt" { return }
' EnjoyBook/Core/AccountStore.swift
# Synthetic metadata only. The gallery target never connects to a service.
cat >> EnjoyBook/Core/AccountStore.swift <<'SWIFT'

extension AccountStore {
    func preview(_ page: String) {
        let groups = page.hasPrefix("categor") ? Array(LibraryView.categories.dropFirst()) : ["中国文学"]
        let books = (1...15).map { i in
            let category = groups[(i - 1) % groups.count]
            return Book(i: String(i), t: i == 3 ? "在潮汐与海风之间的漫长夏日" : "阅读样本第" + String(i) + "册", a: i == 1 ? "一位名字非常长的示例作者" : "示例作者", cat: category, sub: "散文随笔", summary: i == 1 ? "这是一段示例简介，记录沿海小城的清晨、傍晚和四季。潮水退去的时候，人们会沿着沙滩慢慢走回家。" : nil, edition: nil, lang: "zh", tags: nil, rank: i, pages: nil, added: i, n: 2000, revision: nil, previousPages: nil)
        }
        let rows = books.map { CollectionInfo.Entry(i: $0.i) }
        let topics = ["五大名家书房", "城市与远方", "读懂中国与时代", "文学地图", "走近自然", "夏日短篇"].enumerated().map { i, title in
            CollectionInfo(slug: "topic-\(i)", title: title, kind: "topic",
                           subtitle: "阅读样本与多行说明排版预览，了解不同的故事与风景。", items: rows)
        }
        let chart = CollectionInfo(slug: "top100", title: "总榜", kind: "chart", subtitle: "示例榜单", items: rows)
        let charts = (1...10).map { i in
            CollectionInfo(slug: "chart-\(i)", title: i == 10 ? "最近上架" : "榜单样本 \(i)", kind: "chart",
                           subtitle: "示例榜单说明", items: rows)
        }
        catalog = Catalog(books: books, collections: [chart] + charts + topics)
        if page == "connectionError" {
            catalog = Catalog(books: [], collections: nil)
            message = "暂时无法连接书库，请稍后重试"
            return
        }
        if page == "syncError" { syncIssue = "尚未同步 · 请检查网络连接" }
        if page == "notesFilled" || page == "rankFilled" || page == "recentFilled" {
            state.pos["1"] = Mark(ch: 0, r: 0.45, pct: 45, at: 1)
            state.notes = [Mark(ch: 0, r: 0.45, i: "1", heading: "第一章　清晨的海岸",
                                text: "记下这段清晨的光。", quote: "远处传来轮船低低的汽笛声。")]
        }
        if ["recentFilled", "notesFilled"].contains(page) {
            for book in books {
                state.pos[book.i] = Mark(ch: 0, r: 0.45, pct: 45, at: 1)
                if book.i != "1" {
                    state.notes.append(Mark(ch: 0, r: 0.45, i: book.i, heading: "第一章", text: "阅读笔记样本"))
                }
            }
        }
        if page == "library" || page == "filtered" || page == "navigation" {
            if page == "filtered" { libraryCategory = "中国文学" }
            tab = 1
            state.pos["1"] = Mark(ch: 0, r: 0.75, pct: 75, at: 1)
            state.pos["2"] = Mark(ch: 0, r: 0, pct: 0, at: 2)
            state.pos["3"] = Mark(ch: 0, r: 1, pct: 100, at: 3)
        }
        if page == "navigation" {
            account = Account(uid: 1, name: "读者", role: "reader", rev: 0, state: state)
            state.shelf = ["1","2","3"]
        }
        if ["profile", "shelf", "selection", "avatar"].contains(page) || page.hasPrefix("admin") {
            if page.hasPrefix("admin") { client = try? APIClient("https://example.org") }
            account = Account(uid: 1, name: "读者", role: page.hasPrefix("admin") ? "admin" : "reader", rev: 0, state: state)
            state.shelf = (1...9).map { String($0) }
            tab = (["profile", "avatar"].contains(page) || page.hasPrefix("admin")) ? 3 : 2
        }
        if page == "login" || page == "register" { login = true }
        if page == "search" { query = "第1册" }
        if page == "empty" { tab = 1; libraryQuery = "没有结果" }
        if page.hasPrefix("read") {
            if page == "readExcerpt" { account = Account(uid: 1, name: "示例", role: "reader", rev: 0, state: state) }
            client = try? APIClient("https://example.org")
            reading = Reading(book: books[0], mark: nil)
        }
    }
}
SWIFT
sed -i '' 's/@State private var register = false/@State private var register = ProcessInfo.processInfo.environment["SCREEN"] == "register"/' EnjoyBook/Views/LoginView.swift
sed -i '' 's/@State private var selected: Set<String> = .*$/@State private var selected: Set<String> = ProcessInfo.processInfo.environment["SCREEN"] == "selection" ? ["1","3"] : []/' EnjoyBook/Views/LibraryView.swift
sed -i '' 's/@State private var sort = "推荐排序"/@State private var sort = ProcessInfo.processInfo.environment["SCREEN"] == "filtered" ? "最新上架" : "推荐排序"/' EnjoyBook/Views/LibraryView.swift
sed -i '' 's/@State private var choosing = false/@State private var choosing = ProcessInfo.processInfo.environment["SCREEN"] == "selection"/' EnjoyBook/Views/LibraryView.swift
sed -i '' 's/@State private var avatar = false/@State private var avatar = ProcessInfo.processInfo.environment["SCREEN"] == "avatar"/' EnjoyBook/Views/SettingsView.swift
# The gallery uses synthetic invitation records and never sends a request.
python3 - <<'ADMIN'
from pathlib import Path
p = Path("EnjoyBook/Views/SettingsView.swift")
s = p.read_text()
a = s.index("    private func request(_ path:")
b = s.index("\n}\n\nstruct ReadingRankView",a)
s = s[:a] + """    private func request(_ path: String = "invites", id: Int? = nil) async {
        let screen = ProcessInfo.processInfo.environment["SCREEN"]
        let start = 1766995200
        records = ["active", "used", "revoked", "expired"].enumerated().map { i, status in
            let created = start - 86400 * (i + (i == 3 ? 7 : 0))
            return InviteRecord(id: 8-i, tail: i == 3 ? nil : "ABCD", created: created, expires: created+604800,
                                status: status, changed: created+3600)
        }
        if screen == "adminOpenBottom" {
            records = (1...16).map { i in
                InviteRecord(id: i, tail: "ABCD", created: start, expires: start + 604800, status: "used", changed: start+3600)
            }
        }
        loaded = true
        if screen == "adminCode" { codes[8] = "DEMO-ONLY-1234-5678-ABCD" }
        if screen == "adminClosed" { expanded = false }
        if screen == "adminRevoke" { pending = records[0] }
    }
""" + s[b:]
s=s.replace("    private func metric(", """    @State private var showSampleInvites = false
    private func metric(""",1)
s=s.replace("        .sheet(isPresented: $avatar)", """        .navigationDestination(isPresented: $showSampleInvites) { InvitationManager(codes: $inviteCodes) }
        .task {
            if let page = ProcessInfo.processInfo.environment["SCREEN"], page.hasPrefix("admin"), page != "admin", page != "adminBottom" {
                try? await Task.sleep(for: .milliseconds(200))
                showSampleInvites = true
            }
        }
        .sheet(isPresented: $avatar)""",1)
p.write_text(s)
ADMIN
sed -i '' 's/await load(request)/await sampleChapter()/;s/try await ChapterSource.fetch(index, book: book, api: api, initial: initial)/try await Self.sampleSource(index)/' EnjoyBook/Views/ReaderView.swift
# Show the actual paging layout with neighbors on both sides and at the end.
sed -i '' '/^                \.scrollPosition(id: \$currentID)/a\
                .task { await previewTopicPage() }
' EnjoyBook/Views/HomeView.swift
cat >> EnjoyBook/Views/HomeView.swift <<'SWIFT'

private extension TopicShelf {
    func previewTopicPage() async {
        let screen = ProcessInfo.processInfo.environment["SCREEN"]
        guard screen == "homeMiddle" || screen == "homeLast" else { return }
        try? await Task.sleep(for: .milliseconds(300))
        currentID = screen == "homeMiddle" ? topics[2].id : topics.last?.id
    }
}
SWIFT
# Synthetic, high-contrast covers test whether text bleeds through the dock.
sed -i '' '/^        \.accessibilityHidden(true)/i\
        .overlay { if ["navigation","shelf","selection","detail","library","filtered","categoryBooks","categoryAll"].contains(ProcessInfo.processInfo.environment["SCREEN"] ?? "") { PreviewJacket(book: book) } }.clipShape(RoundedRectangle(cornerRadius: 5))
' EnjoyBook/Components/CoverImage.swift
cat >> EnjoyBook/Components/CoverImage.swift <<'SWIFT'

private struct PreviewJacket: View {
    let book: Book
    var body: some View {
        let index = (Int(book.i) ?? 0) - 1
        let colors = [0x273350,0xAA3F2B,0x344E44,0x633045,0x1888AC,0xB17730]
        let color = Color(rgb: colors[index % 6])
        ZStack {
            color
            Circle().fill(.white.opacity(0.20)).offset(x: 20, y: 40)
            VStack(spacing: 8) {
                Text("阅读样本").font(.system(size: 17, weight: .bold, design: .serif))
                Text(String(format: "%02d", index + 1)).font(.system(size: 32, weight: .black, design: .serif))
                Spacer()
                Text("示例作者").font(.caption2)
            }.foregroundStyle(.white).padding(.vertical, 16)
        }
    }
}
SWIFT

# Track state identity across a sequence of tab switches, including the first return.
sed -i '' '/^struct LibraryView: View {/a\
    @State private var probe = UUID()
/^            SearchHeader(library: true)/a\
                .onChange(of: store.tab, initial: true) { _, tab in if tab == 1 { GalleryNavigation.visit(probe) } }
' EnjoyBook/Views/LibraryView.swift
cat >> EnjoyBook/Views/MainTabView.swift <<'SWIFT'

@MainActor enum GalleryNavigation {
    static var initial: UUID?
    static var visits = 0
    static func visit(_ id: UUID) {
        guard ProcessInfo.processInfo.environment["SCREEN"] == "navigation" else { return }
        if let initial { precondition(id == initial, "Tab switch rebuilt library state") }
        initial = id
        visits += 1
    }
    static func exercise(_ store: AccountStore) async {
        for _ in 0..<100 where initial == nil { try? await Task.sleep(for: .milliseconds(100)) }
        precondition(initial != nil)
        store.libraryQuery = "阅读样本"
        for tab in [0, 2, 3, 1, 0, 1] {
            store.select(tab)
            try? await Task.sleep(for: .milliseconds(500))
            precondition(store.tab == tab && store.libraryQuery == "阅读样本" && store.query.isEmpty)
        }
        store.libraryQuery = ""
        precondition(visits >= 2, "Library did not reappear")
    }
}
SWIFT
# An animatable probe in the simulator copy checks actual interpolated values,
# not just the final destination. The shipping executable has no recorder.
sed -i '' '/\.offset(x: position(leaf))/a\
                    .modifier(TurnProbe(fraction: position(leaf) / max(1, width)))
' EnjoyBook/Components/PageView.swift
cat >> EnjoyBook/Components/PageView.swift <<'SWIFT'

final class TurnSamples: @unchecked Sendable {
    static let shared = TurnSamples()
    private let lock = NSLock()
    private var offsets: [CGFloat] = []
    func add(_ x: CGFloat) {
        if x < -0.01 && x > -0.99 { lock.withLock { offsets.append(x) } }
    }
    func reset() { lock.withLock { offsets.removeAll() } }
    var count: Int { lock.withLock { offsets.count } }
}
private struct TurnProbe: ViewModifier, Animatable {
    nonisolated var fraction: CGFloat
    nonisolated var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue; TurnSamples.shared.add(newValue) }
    }
    func body(content: Content) -> some View { content.offset(y: fraction * 0.0001) }
}
SWIFT
cat >> EnjoyBook/Views/ReaderView.swift <<'SWIFT'

extension ReaderView {
    private static func sampleSource(_ index: Int) async throws -> ChapterSource {
        try await Task.sleep(for: .milliseconds(450))
        let content = Chapter(ch: index, heading: "第二章　出海", body: Array(repeating: "船渐渐驶出港湾。阳光照在水面，风里带着海盐的气息。", count: 30), images: nil)
        return ChapterSource(chapter: content)
    }

    private func verifyTurn() async {
        try? await Task.sleep(for: .milliseconds(800))
        let count = TurnSamples.shared.count
        print("Interpolated chapter turn samples: \(count)")
        precondition(count > 0, "Missing chapter animation")
    }

    private func sampleChapter() async {
        var images: [Int: ReaderImage] = [:]
        if request.chapter != nil, ProcessInfo.processInfo.environment["SCREEN"] == "readLocation" {
            await load(request)
            precondition(failure == nil && !loading && ch == 0)
            if request.returning {
                precondition(page == 0 && trail.origin == nil && focusRange == nil)
                await galleryReady()
            } else {
                precondition(page > 0 && focusRange?.location == request.offset)
                try? await Task.sleep(for: .milliseconds(250))
                jumpBack()
            }
            return
        }
        if request.chapter == 1 {
            let previous = pages
            let observer = Task {
                for _ in 0..<20 {
                    guard ch == 0 else { break }
                    precondition(hasPage && pages === previous && failure == nil, "Old page disappeared during chapter load")
                    try? await Task.sleep(for: .milliseconds(15))
                }
            }
            await load(request)
            await observer.value
            precondition(ch == 1 && page == 0 && hasPage && !loading && failure == nil)
            await verifyTurn()
            await galleryReady()
            return
        }
        let mode = ProcessInfo.processInfo.environment["SCREEN"]
        face = ["readHei": ReaderFace.hei, "readSong": .song, "readKai": .kai, "readXiaoWei": .xiaoWei][mode ?? ""] ?? .system
        scroll = mode == "readScrollNote" || mode == "readWindow"
        let ink = mode?.hasPrefix("readInk") == true
        theme = ink ? 4 : 0
        if mode?.hasPrefix("readNight") == true { theme = 2 }
        if mode?.hasPrefix("readDeep") == true { theme = 7 }
        if let id = ["readCream": 1, "readMint": 3, "readBlue": 5, "readPink": 6][mode ?? ""] {
            theme = id
        }
        let heading = "第一章　清晨的海岸"
        let body = (0..<15).map { i in
            i % 2 == 0 ? "天刚亮，海风从半开的窗户里吹进来。桌上摊着一封还没写完的信，信纸的边角轻轻地颤动。走下楼时，街角的面包店已经亮起了灯。" : "沿着堤岸走，远处传来轮船低低的汽笛声。一位老人把收好的渔网搭在肩头，回身对我笑了笑。"
        }
        toc = [ChapterInfo(heading: heading, label: heading, offset: 0, n: 1000, toc: 1, bodyStart: nil)]
        content = Chapter(ch: 0, heading: heading, body: body, images: nil)
        if mode == "readArt" || mode == "readInkArt" {
            // A generated color plate exercises the same conversion as illustrated books.
            let bounds = CGRect(x: 0, y: 0, width: 360, height: 192)
            let sample = UIGraphicsImageRenderer(bounds: bounds).image { _ in
                UIColor(red: 0.95, green: 0.77, blue: 0.52, alpha: 1).setFill()
                UIRectFill(bounds)
                UIColor.systemOrange.setFill()
                UIBezierPath(ovalIn: CGRect(x: 230, y: 35, width: 63, height: 63)).fill()
                UIColor.systemTeal.setFill()
                UIRectFill(CGRect(x: 0, y: 113, width: 360, height: 79))
                for i in 0..<7 {
                    UIColor.white.withAlphaComponent(0.65).setFill()
                    UIRectFill(CGRect(x: 230 + i * 4, y: 118 + i * 10, width: 64 - i * 8, height: 2))
                }
                UIColor(red: 0.10, green: 0.23, blue: 0.32, alpha: 1).setFill()
                UIBezierPath(ovalIn: CGRect(x: -121, y: 85, width: 292, height: 74)).fill()
                UIRectFill(CGRect(x: 70, y: 31, width: 17, height: 84))
                UIColor.systemRed.setFill()
                UIRectFill(CGRect(x: 66, y: 35, width: 25, height: 8))
                UIColor.white.setFill()
                UIRectFill(CGRect(x: 74, y: 46, width: 9, height: 10))
            }
            let artwork = ReaderImage(sample)
            precondition((artwork.display(on: paper) === sample) == !ink)
            images = [1: artwork]
            content = Chapter(ch: 0, heading: heading, body: [body[0], "", body[1]], images: nil)
        }
        ratio = mode == "read2" ? 0.54 : 0
        loading = false
        while size.width < 60 || size.height < 60 { try? await Task.sleep(for: .milliseconds(16)) }
        guard let initial = content else { preconditionFailure() }
        let sample = ChapterSource(chapter: initial, images: images)
        let result = try! await buffer.prepare(0, metrics: metrics, priority: .userInitiated) { sample }
        pages = result.pages
        page = pages.index(at: ratio)
        if mode == "readTurn" || mode == "readWarm" || mode == "readBack" {
            toc.append(ChapterInfo(heading: "第二章　出海", label: "第二章", offset: 1000, n: 750, toc: 1, bodyStart: nil))
            page = pages.ranges.count - 1
            precondition(pages.slice(page) === pages.slice(page))
            if mode != "readTurn" {
                let ready = try! await prepare(1, metrics, priority: .utility)
                let cached = try! await prepare(1, metrics)
                precondition(cached.pages === ready.pages)
            }
            try? await Task.sleep(for: .seconds(1))
            TurnSamples.shared.reset()
            turn(1)
            if mode == "readTurn" { return }
            precondition(ch == 1 && page == 0 && !loading)
            await verifyTurn()
            if mode == "readBack" {
                TurnSamples.shared.reset()
                turn(-1)
                precondition(ch == 0 && pages === result.pages && page == pages.ranges.count - 1)
                await verifyTurn()
            }
            await galleryReady()
            return
        }
        try? await Task.sleep(for: .seconds(1))
        for _ in 0..<100 where pages.ranges.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if mode == "read" {
            for viewport in [CGSize(width: 280, height: 418), CGSize(width: 353, height: 678),
                             CGSize(width: 390, height: 776), CGSize(width: 724, height: 270)] {
                guard let content else { preconditionFailure("No sample chapter") }
                let mixed = Chapter(ch: 0, heading: "序", body: ["「第 12 章……」“Hello!”", String(repeating: "https://example.org/antidisestablishmentarianism-1234567890", count: 4)] + content.body, images: nil)
                let result = Pages(mixed, images: [:], paper: paper, size: viewport)
                precondition(result.ranges.first?.location == 0 && result.ranges.last.map { NSMaxRange($0) } == result.text.length)
                for i in result.ranges.indices {
                    let test = UITextView(usingTextLayoutManager: false)
                    test.frame = CGRect(origin: .zero, size: viewport)
                    test.isScrollEnabled = false
                    test.textContainerInset = .zero
                    test.textContainer.lineFragmentPadding = 0
                    test.attributedText = result.slice(i)
                    test.layoutIfNeeded()
                    test.layoutManager.ensureLayout(for: test.textContainer)
                    let box = test.layoutManager.usedRect(for: test.textContainer)
                    precondition(box.width <= viewport.width + 1 && box.height <= viewport.height + 1,
                                 "Page text exceeds viewport")
                }
            }
            for option in ReaderFace.allCases {
                if let name = option.postScriptName {
                    precondition(UIFont(name: name, size: 19)?.fontName == name, "Font not registered: " + name)
                }
            }
            precondition(pages.ranges.count >= 2)
            if let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first {
                func checkBounds(_ view: UIView) {
                    if let textView = view as? UITextView, !textView.text.isEmpty {
                        precondition(abs(textView.bounds.width - size.width) <= 1, "Unexpected page width")
                    }
                    for child in view.subviews { checkBounds(child) }
                }
                checkBounds(window)
            }
            precondition(pages.ranges.last.map { NSMaxRange($0) } == pages.text.length)
            var previous = 0
            for range in pages.ranges {
                precondition(range.location == previous)
                previous = NSMaxRange(range)
            }
        }
        if ink {
            precondition(paper.eink && paper.stroke < -1 && UIImage(named: "InkGrain") != nil)
            if mode == "readInkNext" {
                TurnSamples.shared.reset()
                turn(1)
                try? await Task.sleep(for: .milliseconds(350))
                precondition(page == 1 && TurnSamples.shared.count == 0)
            }
        }
        focus = ["readHei", "readSong", "readKai", "readXiaoWei", "readCream", "readMint", "readBlue", "readPink", "read", "read2", "readInk", "readInkNext", "readArt", "readInkArt"].contains(mode ?? "")
        switch mode {
        case "readLocation":
            let hit = pages.bodyText.range(of: "海风", options: .backwards)
            precondition(hit.location != NSNotFound)
            navigate(Destination(chapter: 0, offset: hit.location, match: "海风"))
            return
        case "readWindow":
            focus = true
            toc.append(ChapterInfo(heading: "第二章　出海", label: "第二章", offset: 1000, n: 750, toc: 1, bodyStart: nil))
            _ = try! await prepare(1, metrics)
            try? await Task.sleep(for: .milliseconds(550))
            guard let driver = capture.coordinator, let tv = driver.view else { preconditionFailure("No scroll view") }
            precondition(driver.sections.count == 2 && tv.text.contains("出海"))
            tv.setContentOffset(CGPoint(x: 0, y: 190), animated: false)
            capture.save()
            precondition(ch == 0 && (textOffset ?? 0) > 0)
            tv.setContentOffset(CGPoint(x: 0, y: tv.contentSize.height - tv.bounds.height), animated: false)
            capture.save()
            precondition(ch == 1 && endOfBook)
        case "readZoom":
            let driver = PlateView.Coordinator(turn: { _ in })
            let view = UIScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 500))
            view.delegate = driver
            driver.page.frame = view.bounds
            view.addSubview(driver.page)
            view.contentSize = view.bounds.size
            view.maximumZoomScale = 5
            driver.zoomAtPoint(view, at: CGPoint(x: 160,y: 220), animated: false)
            precondition(abs(view.zoomScale - 2.5) < 0.01)
            driver.zoomAtPoint(view, at: .zero, animated: false)
            precondition(view.zoomScale == 1)
        case "readSearch":
            searchTerm = "海风"
            searchResults = [BookHit(ch: 0, offset: 4, match: "海风", before: "天刚亮，", after: "从半开的窗户里吹进来。")]
            sheet = .search
        case "readReturn":
            focus = true
            rememberPlace()
            page = 1
            precondition(showPrevious && trail.origin?.chapter == 0)
        case "readEnd":
            focus = true
            page = pages.ranges.count - 1
            precondition(endOfBook)
        case "readPageNote", "readScrollNote", "readExcerpt", "readShare", "readCross":
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { preconditionFailure() }
            func findText(_ view: UIView) -> UITextView? {
                if let tv = view as? UITextView, tv.text.contains("清晨的海岸") && tv.text.contains("天刚亮") { return tv }
                for v in view.subviews { if let result = findText(v) { return result } }
                return nil
            }
            guard let tv = findText(window), let coordinator = tv.delegate as? PageView.Coordinator else { preconditionFailure() }
            let selection = "天刚亮，海风从半开的窗户里吹进来。"
            let range = (tv.text as NSString).range(of: selection)
            precondition(tv.isSelectable && tv.isScrollEnabled == scroll && range.location != NSNotFound)
            let initialFocus = focus
            let initialPage = page
            tv.becomeFirstResponder()
            tv.selectedRange = range
            coordinator.textViewDidChangeSelection(tv)
            coordinator.startedWithSelection = true
            coordinator.handleTap(at: CGPoint(x: tv.bounds.maxX - 4, y: tv.bounds.maxY - 16))
            precondition(tv.selectedRange.length == 0 && !tv.isFirstResponder && !coordinator.selectionActive)
            precondition(focus == initialFocus && page == initialPage && sheet == nil)
            tv.selectedRange = range
            coordinator.textViewDidChangeSelection(tv)
            precondition(capture.dismissSelection() && !capture.dismissSelection())
            precondition(tv.selectedRange.length == 0 && sheet == nil)
            tv.selectedRange = range
            coordinator.textViewDidChangeSelection(tv)
            let menu = coordinator.textView(tv, editMenuForTextIn: range, suggestedActions: [])
            let tools = menu?.children.first as? UIMenu
            let quick = mode == "readExcerpt"
            let index = mode == "readShare" ? 3 : mode == "readCross" ? 4 : quick ? 1 : 0
            guard let action = tools?.children[index] as? UIAction else { preconditionFailure() }
            UIButton(primaryAction: action).sendActions(for: .primaryActionTriggered)
            if mode == "readShare" { precondition(sheet == .share && selectedExcerpt == selection) }
            else if mode == "readCross" {
                precondition(tv.isScrollEnabled && NSMaxRange(tv.selectedRange) > pages.ranges[1].location)
                precondition((tv.text as NSString).substring(with: tv.selectedRange).hasPrefix(selection))
                precondition(capture.dismissSelection())
                precondition(!tv.isScrollEnabled && !coordinator.expanded && tv.selectedRange.length == 0)
                precondition(page == initialPage && focus == initialFocus)
            } else if quick {
                precondition(showingExcerpt && quote.isEmpty && store.state.notes.first?.quote == selection)
                updateMarks()
                try? await Task.sleep(for: .milliseconds(250))
                precondition(coordinator.painted.count == 1)
                let mark = coordinator.painted[0].1
                guard let passage = mark.passage else { preconditionFailure("No anchor") }
                choose(0, passage, selection, .excerpt)
                precondition(editingMark == mark && sheet == .note)
                lineStyle = 1
                precondition(addNote(false))
                precondition(store.state.notes.filter { $0.passage == passage }.count == 1)
                precondition(store.state.notes.first?.inkStyle == 1)
                sheet = nil
                try? await Task.sleep(for: .milliseconds(500))
                precondition(passage.offset == 0)
                let style = tv.textStorage.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? NSNumber
                precondition(style?.intValue == NSUnderlineStyle.single.union(.patternDash).rawValue)
            }
            else { precondition(quote == selection && sheet == .note) }
        case "readNightFailure": failure = "暂时无法连接书库"
        case "readNightTheme": sheet = .colors
        case "readDeepPatterns": patterns = true; sheet = .colors
        case "readNightLive":
            theme = 0
            sheet = .colors
            try? await Task.sleep(for: .seconds(1))
            choosePaper(2)
        case "readType", "readDeepType": sheet = .settings
        case "readTheme", "readInkSettings": sheet = .colors
        case "readPatterns": patterns = true; sheet = .colors
        case "readJump", "readNightJump": sheet = .jump
        case "readTOC", "readDeepTOC":
            for i in 2...20 {
                let title = "第\(i)章　沿着海岸线"
                toc.append(ChapterInfo(heading: title, label: title, offset: (i-1)*1000, n: 1000, toc: 1, bodyStart: nil))
            }
            sheet = .contents
        case "readNotes", "readNightNotes": sheet = .notes
        case "readEditor", "readDeepEditor": sheet = .note
        default: break
        }
        await galleryReady()
    }
}
SWIFT
# Push gallery destinations through the same stack and dock as the shipping app.
sed -i '' '/^            root(0, current)/s/HomeView()/GalleryHome()/' EnjoyBook/Views/MainTabView.swift
cat >> EnjoyBook/Views/MainTabView.swift <<'SWIFT'

private struct GalleryHome: View {
    @Environment(AccountStore.self) private var store
    @State private var pushed = false
    private let page = (ProcessInfo.processInfo.environment["SCREEN"] ?? "").replacingOccurrences(of: "Bottom", with: "")
    var body: some View {
        HomeView()
            .navigationDestination(isPresented: $pushed) {
                if let book = store.catalog.books.first {
                    switch page {
                    case "categories": CategoryList()
                    case "categoryBooks": CategoryBooks(category: "中国文学")
                    case "categoryAll": CategoryBooks(category: "全部")
                    case "detail": BookDetail(book: book)
                    case "topics": CollectionList(kind: "topic")
                    case "charts": CollectionList(kind: "chart")
                    case "collection": CollectionPage(list: store.catalog.collections![0])
                    case "authors": AuthorsView()
                    case "rank", "rankFilled": ReadingRankView()
                    case "recent", "recentFilled": RecentReadingView()
                    default: NotesView()
                    }
                }
            }
            .task {
                if ["categories","categoryBooks","categoryAll","detail","topics","charts","collection","authors","notes","rank","notesFilled","rankFilled","recent","recentFilled"].contains(page) {
                    try? await Task.sleep(for: .milliseconds(200))
                    pushed = true
                }
            }
    }
}
SWIFT
sed -n '/^private struct LaunchView:/,$p' EnjoyBook/EnjoyBookApp.swift > launch.swift
cat > EnjoyBook/EnjoyBookApp.swift <<'SWIFT'
import SwiftUI
import UIKit
@MainActor private func scrollToEnd(_ view: UIView) -> Bool {
    guard !view.isHidden, view.alpha > 0 else { return false }
    if let scroll = view as? UIScrollView, scroll.bounds.height > 200,
       scroll.contentSize.height > scroll.bounds.height {
        if let list = scroll as? UICollectionView,
           let section = (0..<list.numberOfSections).last(where: { list.numberOfItems(inSection: $0) > 0 }) {
            list.scrollToItem(at: IndexPath(item: list.numberOfItems(inSection: section)-1, section: section), at: .bottom, animated: false)
            return true
        }
        let end = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
        scroll.setContentOffset(CGPoint(x: 0, y: end), animated: false)
        return true
    }
    return view.subviews.contains { scrollToEnd($0) }
}
@MainActor func galleryReady() async {
    // Let the initial layout, cover and sheet transitions finish before capturing.
    try? await Task.sleep(for: .seconds(2))
    guard !Task.isCancelled else { return }
    if ProcessInfo.processInfo.environment["SCREEN"]?.hasSuffix("Bottom") == true {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.keyWindow else { return }
        // Let lazy grids refine their estimated heights after jumping to the last row.
        for _ in 0..<3 {
            guard scrollToEnd(window) else { return }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
    try? Data("ready".utf8).write(to: URL.documentsDirectory.appending(path: "ready"))
}
@main struct Gallery: App {
    @State private var store = AccountStore()
    var body: some Scene {
        WindowGroup {
            let page = (ProcessInfo.processInfo.environment["SCREEN"] ?? "home").replacingOccurrences(of: "Bottom", with: "")
            if page == "launch" {
                LaunchView().ignoresSafeArea().task { await galleryReady() }
            } else {
                MainTabView().environment(store).tint(Glacier.action).preferredColorScheme(.light)
                    .task {
                        store.preview(page)
                        if page == "navigation" { await GalleryNavigation.exercise(store) }
                        if !page.hasPrefix("read") { await galleryReady() }
                    }
            }
        }
    }
}
SWIFT
cat launch.swift >> EnjoyBook/EnjoyBookApp.swift
runtime=$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys;print([x["identifier"] for x in json.load(sys.stdin)["runtimes"] if "iOS" in x["identifier"]][-1])')
if [[ "$GALLERY_SUITE" == compact ]];then
  model="iPhone-SE-3rd-generation"
else
  model="iPad-mini-A17-Pro"
fi
udid=$(xcrun simctl create Review "com.apple.CoreSimulator.SimDeviceType.$model" "$runtime")
xcrun simctl boot "$udid"
xcodebuild -quiet -project EnjoyBook.xcodeproj -scheme EnjoyBook -configuration Debug -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData ENJOYBOOK_API_BASE_URL=https://example.org/enjoy-book build
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyBook.app
container=$(xcrun simctl get_app_container "$udid" app.enjoybook.ios data)
ready="$container/Documents/ready"
failures=0
inkPages="readInk readInkNext readInkMenu readInkSettings readArt readInkArt"
boundaryPages="readNightTheme readNightLive readDeepPatterns readDeepType readTurn readWarm readBack readNightNotes readDeepTOC readNightJump readDeepEditor readNightFailure"
libraryPages="chartsBottom collectionBottom homeBottom libraryBottom shelfBottom adminBottom adminOpenBottom categoryAllBottom recentFilledBottom notesFilledBottom topicsBottom home homeHeld categories categoryBooks categoryAll admin adminOpen adminCode adminClosed adminRevoke selection shelf detail homeMiddle homeLast launch rank rankFilled avatar library navigation filtered profile login register recent recentFilled search empty topics charts collection authors notes notesFilled connectionError syncError"
readerPages="read readWindow readLocation readZoom readCross readSearch readReturn readEnd readShare readHei readSong readKai readXiaoWei readPageNote readScrollNote readExcerpt read2 readMenu readMenuHeld readInkHeld readTOC readNotes readEditor readType readTheme readPatterns readJump readCream readMint readBlue readPink $boundaryPages $inkPages"
case "${GALLERY_SUITE:-all}" in
    selection) pages="readExcerpt readCross readPageNote readScrollNote readShare" ;;
    compact|tablet) pages="home library shelf admin login register detail notesFilled authors readMenu readSearch readTOC readNightTheme readInkMenu";;
    library) pages="$libraryPages" ;;
    reader) pages="$readerPages" ;;
    *) pages="$libraryPages $readerPages" ;;
esac
if [[ "${GITHUB_REF_NAME:-}" == codex/ios-eink ]]; then pages="read $inkPages"; fi
if [[ "${GITHUB_REF_NAME:-}" == codex/ios-smooth* ]]; then pages="read readTurn readWarm readInk home library"; fi
if [[ "${GITHUB_REF_NAME:-}" == codex/ios-boundaries* ]]; then pages="$boundaryPages"; fi
if [[ "${GITHUB_REF_NAME:-}" == codex/ios-navigation* ]]; then pages="library navigation filtered home shelf profile empty syncError authors"; fi
for page in $pages; do
    for retry in 1 2; do
        rm -f "$ready"
        if SIMCTL_CHILD_SCREEN="$page" xcrun simctl launch --terminate-running-process "$udid" app.enjoybook.ios; then
            for attempt in {1..60}; do
                if test -f "$ready"; then break; fi
                sleep 1
            done
        fi
        if test -f "$ready"; then break; fi
    done
    if ! test -f "$ready"; then
        echo "::error::$page failed to render"
        failures=$((failures + 1))
        xcrun simctl terminate "$udid" app.enjoybook.ios || true
        continue
    fi
    sleep 0.6
    xcrun simctl io "$udid" screenshot "screens/$page.png"
    # Keep a small preview available in the build log if the artifact host is blocked.
    sips -Z 852 -s format jpeg -s formatOptions 85 "screens/$page.png" --out preview.jpg >/dev/null
    base64 -i preview.jpg -b 3000 | sed "s/^/gallery-$page /"
    echo
    xcrun simctl terminate "$udid" app.enjoybook.ios || failures=$((failures + 1))
done
exit "$failures"
