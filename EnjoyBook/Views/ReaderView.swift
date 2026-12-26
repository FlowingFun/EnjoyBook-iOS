import SwiftUI

struct ReaderView: View {
    let reading: Reading
    let api: APIClient
    @Environment(AccountStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("fontSize") private var fontSize = 20.0
    @AppStorage("lineGap") private var gap = 9.0
    @AppStorage("theme") private var theme = 0
    @AppStorage("serif") private var serif = true
    @AppStorage("scroll") private var scroll = false
    @AppStorage("shade") private var shade = 0.0

    @State private var toc: [ChapterInfo] = []
    @State private var content: Chapter?
    @State private var images: [Int: UIImage] = [:]
    @State private var plate: UIImage?
    @State private var pages = Pages()
    @State private var ch = 0
    @State private var page = 0
    @State private var ratio = 0.0
    @State private var size = CGSize.zero
    @State private var focus = false
    @State private var loading = true
    @State private var failure: String?
    @State private var sheet: Panel?
    @State private var quote = ""
    @State private var thought = ""
    @State private var request = Destination()
    @State private var zoomReset = UUID()

    private struct Destination: Equatable {
        let id = UUID()
        var chapter: Int?
        var anchor = 0.0
    }
    private enum Panel: Int, Identifiable {
        case contents, note, settings
        var id: Int { rawValue }
    }
    private var book: Book { reading.book }
    private var paper: Paper { Paper(size: fontSize, spacing: gap, theme: theme, serif: serif, scrolling: scroll) }
    private var heading: String { toc.indices.contains(ch) ? toc[ch].heading : book.t }
    private var progress: Int {
        guard toc.indices.contains(ch), let last = toc.last else { return 0 }
        if book.isAlbum { return Int((Double(ch + 1) * 100 / Double(toc.count)).rounded()) }
        if ch == toc.count - 1 && (scroll ? ratio >= 0.999 : page == pages.ranges.count - 1) { return 100 }
        let value = Double(toc[ch].offset) + Double(toc[ch].n) * ratio
        return Int(value * 100 / Double(max(1, last.offset + last.n)))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !focus || loading || failure != nil { header }
            GeometryReader { geometry in
                ZStack {
                    if let failure {
                        ContentUnavailableView {
                            Label("暂时无法打开", systemImage: "book.closed")
                        } description: {
                            Text(failure)
                        } actions: {
                            Button("重试") { request = Destination(chapter: request.chapter, anchor: request.anchor) }
                        }
                    } else if loading { ProgressView() }
                    else if let plate {
                        PlateView(image: plate, size: geometry.size, turn: turn).id(zoomReset)
                    } else if pages.ranges.indices.contains(page) {
                        PageView(text: scroll ? pages.text : pages.slice(page),
                                 scroll: scroll, ratio: ratio, position: { ratio = $0; save() },
                                 selected: { quote = $0 }, turn: turn)
                            .id(ch)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .onChange(of: geometry.size, initial: true) { _, value in size = value; layout() }
            }
            .frame(maxWidth: book.isAlbum ? .infinity : 740)
            .padding(.horizontal, book.isAlbum ? 0 : 22)
            .padding(.vertical, book.isAlbum ? 0 : 14)
            if !focus { footer.disabled(loading || failure != nil) }
            else if book.isAlbum { Button("退出专注") { focus = false } }
        }
        .foregroundStyle(Color(uiColor: paper.ink))
        .tint(Color(uiColor: paper.ink))
        .background(paper.background.ignoresSafeArea())
        .overlay { Color.black.opacity(shade).ignoresSafeArea().allowsHitTesting(false) }
        .preferredColorScheme(paper.night ? .dark : .light)
        .statusBarHidden(focus)
        .onChange(of: paper) { layout() }
        .task(id: request) { await load(request) }
        .task(id: phase) { await countTime() }
        .onDisappear { Task { await store.flush() } }
        .sheet(item: $sheet) { panel in
            NavigationStack {
                switch panel {
                case .contents: contents
                case .note: editor
                case .settings: settings
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        HStack {
            Button("返回", systemImage: "chevron.left") { dismiss() }
            Spacer()
            Text(heading).font(.subheadline).lineLimit(1)
            Spacer()
            Menu {
                ShelfButton(book: book)
                Button("专注阅读", systemImage: "viewfinder") { focus = true }
                if book.isAlbum { Button("恢复整页") { zoomReset = UUID() } }
            } label: { Label("更多", systemImage: "ellipsis.circle") }
        }.labelStyle(.iconOnly).padding(.horizontal, 20).frame(height: 44)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if let issue = store.syncIssue { Text(issue).font(.caption) }
            HStack {
                Button("上一页", systemImage: "chevron.left") { turn(-1) }
                Spacer()
                if !book.isAlbum && !scroll { Text("\(page + 1) / \(pages.ranges.count)  ·") }
                Text("\(progress)%")
                Spacer()
                Button("下一页", systemImage: "chevron.right") { turn(1) }
            }.font(.subheadline.monospacedDigit()).padding(.horizontal)
            HStack {
                Button("目录", systemImage: "list.bullet") { sheet = .contents }
                Spacer()
                Button("排版与主题", systemImage: "textformat.size") { sheet = .settings }
                Spacer()
                Button("书签", systemImage: pin == nil ? "bookmark" : "bookmark.fill") { togglePin() }
                Spacer()
                Button("笔记", systemImage: "square.and.pencil") { sheet = .note }
            }.font(.title3).padding(.horizontal, 12).padding(.vertical, 5).modifier(ReaderBar())
        }.labelStyle(.iconOnly).controlSize(.large).buttonStyle(.borderless).padding(.horizontal, 18).padding(.bottom, 8)
    }

    private var contents: some View {
        ScrollViewReader { proxy in
            List(toc.indices, id: \.self) { index in
                Button {
                    sheet = nil
                    request = Destination(chapter: index)
                } label: {
                    HStack {
                        Text(toc[index].label)
                        if index == ch { Spacer(); Image(systemName: "checkmark") }
                    }
                }
            }.onAppear { proxy.scrollTo(ch, anchor: .center) }
        }.navigationTitle("目录").navigationBarTitleDisplayMode(.inline)
    }

    private var settings: some View {
        Form {
            Picker("纸色", selection: $theme) {
                Text("雪白").tag(0)
                Text("暖纸").tag(1)
                Text("夜间").tag(2)
            }.pickerStyle(.segmented)
            LabeledContent("亮度") { Slider(value: $shade, in: 0...0.65).environment(\.layoutDirection, .rightToLeft) }
            if !book.isAlbum {
                Stepper("字号  \(Int(fontSize))", value: $fontSize, in: 14...34)
                Stepper("行距  \(Int(gap))", value: $gap, in: 2...18)
                Toggle("宋体", isOn: $serif)
                Toggle("滚动阅读", isOn: $scroll)
            }
        }.navigationTitle("阅读设置").navigationBarTitleDisplayMode(.inline)
    }

    private var editor: some View {
        Form {
            Section("摘录") { TextField("长按正文选文，或在此输入", text: $quote, axis: .vertical) }
            Section("笔记") { TextField("写下你的想法", text: $thought, axis: .vertical).lineLimit(4...10) }
        }.navigationTitle("写笔记").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("保存") {
                addNote(false)
                sheet = nil
                quote = ""
                thought = ""
            }.disabled((quote.isEmpty && thought.isEmpty) || quote.unicodeScalars.count > 4000 || thought.unicodeScalars.count > 4000)
        }
    }

    private var pin: Mark? {
        store.state.notes.first {
            $0.i == book.i && $0.pin == true && $0.ch == ch &&
            (book.isAlbum || (scroll ? abs($0.r - ratio) < 0.001 : pages.index(at: $0.r) == page))
        }
    }

    private func togglePin() {
        if let pin { store.change { $0.notes.removeAll { $0 == pin } } }
        else { addNote(true) }
    }

    private func addNote(_ pin: Bool) {
        guard toc.indices.contains(ch) else { return }
        let note = Mark(ch: ch, r: ratio, joined: true, toc: toc[ch].toc, i: book.i, heading: heading,
                        text: pin ? "书签 · \(progress)%" : thought, quote: pin ? "" : quote, pin: pin)
        store.change { if !$0.notes.contains(note) { $0.notes.insert(note, at: 0) } }
    }

    private func save() {
        guard !loading, failure == nil, toc.indices.contains(ch), store.reading?.id == reading.id else { return }
        let mark = Mark(ch: ch, r: ratio, joined: true, toc: toc[ch].toc, pct: progress,
                        at: Int(Date.now.timeIntervalSince1970 * 1000))
        store.change { $0.pos[book.i] = mark }
    }

    private func layout() {
        guard let content, size.width > 60, size.height > 60 else { return }
        pages = Pages(content, images: images, paper: paper, size: size)
        page = pages.index(at: ratio)
    }

    private func turn(_ delta: Int) {
        guard !loading else { return }
        if delta == 0 { focus.toggle(); return }
        quote = ""
        if !book.isAlbum && !scroll && pages.ranges.indices.contains(page + delta) {
            page += delta
            ratio = pages.starts[page]
            save()
        } else if toc.indices.contains(ch + delta) {
            request = Destination(chapter: ch + delta, anchor: delta < 0 && !book.isAlbum ? 1 : 0)
        }
    }

    private func load(_ target: Destination) async {
        loading = true
        failure = nil
        do {
            var index = target.chapter ?? reading.mark?.ch ?? 0
            var anchor = target.anchor
            if let count = book.pages, count > 0 {
                if target.chapter == nil && book.i == "930085" && book.revision == 74 && reading.mark?.toc != 74 {
                    let removed = [80,151,252,303,354].filter { $0 < index }.count
                    index -= removed
                }
                index = min(count - 1, max(0, index))
                let data = try await api.data("volume/\(book.i)/\(index)")
                guard let image = UIImage(data: data) else { throw ServiceError.corrupt }
                try Task.checkCancellation()
                plate = image
                if toc.isEmpty {
                    toc = (0..<count).map { n in
                        let title = "第 \(n + 1) 页"
                        return ChapterInfo(heading: title, label: title, offset: n, n: 1, toc: book.revision, bodyStart: nil)
                    }
                }
            } else {
                var initial: Chapter?
                if target.chapter == nil {
                    let query = reading.mark.map { "?ch=\($0.ch)" } ?? ""
                    let doc: Contents = try await api.fetch("book/\(book.i)/toc" + query)
                    guard !doc.chapters.isEmpty else { throw ServiceError.corrupt }
                    toc = doc.chapters
                    (index, anchor) = doc.locate(reading.mark, in: book)
                    if doc.chapter.ch == index { initial = doc.chapter }
                }
                let chapter: Chapter
                if let initial { chapter = initial }
                else { chapter = try await api.fetch("book/\(book.i)/ch/\(index)") }
                guard chapter.ch == index, toc.indices.contains(index) else { throw ServiceError.corrupt }
                var artwork: [Int: UIImage] = [:]
                for image in chapter.images ?? [] {
                    let data: Data
                    if let path = image.path { data = try await api.data(path) }
                    else if let bytes = Data(base64Encoded: image.base64 ?? "") { data = bytes }
                    else { throw ServiceError.corrupt }
                    guard let decoded = UIImage(data: data) else { throw ServiceError.corrupt }
                    artwork[image.line] = decoded
                }
                try Task.checkCancellation()
                content = chapter
                images = artwork
            }
            ch = index
            ratio = anchor
            layout()
            loading = false
            save()
        } catch {
            guard !Task.isCancelled else { return }
            if case ServiceError.http(401) = error { store.sessionExpired(); return }
            failure = error.localizedDescription
            focus = false
            loading = false
        }
    }

    private func countTime() async {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM dd yyyy"
        while phase == .active {
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            if !loading && failure == nil && store.reading?.id == reading.id {
                let key = formatter.string(from: .now)
                store.change { $0.time += 10; $0.days[key, default: 0] += 10 }
            }
        }
    }
}

private struct ReaderBar: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.thinMaterial, in: Capsule())
        }
        #else
        content.background(.thinMaterial, in: Capsule())
        #endif
    }
}
