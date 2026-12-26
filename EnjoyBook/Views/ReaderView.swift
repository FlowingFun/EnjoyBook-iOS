import SwiftUI

struct ReaderView: View {
    let reading: Reading
    let api: APIClient
    @Environment(AccountStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("fontSize") private var fontSize = 19.0
    @AppStorage("lineHeight") private var lineHeight = 1.85
    @AppStorage("readerMargin") private var margin = 20.0
    @AppStorage("readerBold") private var bold = false
    @AppStorage("readerIndent") private var indent = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("theme") private var theme = 0
    @AppStorage("serif") private var serif = false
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
    @State private var focus = true
    @State private var loading = true
    @State private var failure: String?
    @State private var sheet: Panel?
    @State private var quote = ""
    @State private var thought = ""
    @State private var request = Destination()
    @State private var migration: Contents.Migration?
    @State private var targetPercent = 0.0
    @State private var zoomReset = UUID()

    private struct Destination: Equatable {
        let id = UUID()
        var chapter: Int?
        var anchor = 0.0
    }
    private enum Panel: Int, Identifiable {
        case contents, note, settings, colors, jump, notes
        var id: Int { rawValue }
    }
    private var book: Book { reading.book }
    private var paper: Paper { Paper(size: fontSize, lineHeight: lineHeight, bold: bold, indent: indent, theme: theme, serif: serif, scrolling: scroll) }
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
            Button { toggleControls() } label: {
                Text(book.t + "　" + heading).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 42)
            }
            .opacity(focus ? 1 : 0).disabled(!focus)
            GeometryReader { geometry in
                ZStack {
                    if let failure {
                        ContentUnavailableView {
                            Label("暂时无法打开", image: "eb-book-open")
                        } description: {
                            Text(failure)
                        } actions: {
                            Button("重试") { request = Destination(chapter: request.chapter, anchor: request.anchor) }
                        }
                    } else if loading { ProgressView() }
                    else if let plate {
                        PlateView(image: plate, size: geometry.size, turn: turn).id(zoomReset)
                    } else if pages.ranges.indices.contains(page) {
                        PageView(viewport: geometry.size, text: scroll ? pages.text : pages.slice(page),
                                 scroll: scroll, ratio: ratio, position: { ratio = $0; save() },
                                 selected: { quote = $0 }, turn: { direction in
                                     if focus { turn(direction) } else { toggleControls() }
                                 })
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .id(ch)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .onChange(of: geometry.size, initial: true) { _, value in size = value; layout() }
            }
            .layoutPriority(1)
            HStack(spacing: 0) {
                Button {
                    targetPercent = Double(progress)
                    sheet = .jump
                } label: {
                    Text(book.isAlbum ? "\(ch + 1) / \(toc.count)" :
                            scroll ? "第 \(ch + 1) 章" : "\(page + 1) / \(pages.ranges.count)")
                }
                Spacer()
                if let issue = store.syncIssue { Text(issue).lineLimit(1) }
                Spacer()
                Button("\(progress)%") { toggleControls() }
            }
            .frame(height: 36).opacity(focus && !loading && failure == nil ? 1 : 0).disabled(!focus || loading || failure != nil)
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(Color(uiColor: paper.ink).opacity(0.64))
        .padding(.horizontal, book.isAlbum ? 6 : margin)
        .padding(.top, 14)
        .frame(maxWidth: book.isAlbum ? .infinity : 830)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            if !focus || failure != nil || loading {
                header.padding(.top, 14).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if !focus && failure == nil && !loading {
                footer.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .tint(paper.accent)
        .background(paper.background.ignoresSafeArea())
        .overlay { Color.black.opacity(shade).ignoresSafeArea().allowsHitTesting(false) }
        .preferredColorScheme(paper.night ? .dark : .light)
        .accessibilityAction(.escape) { dismiss() }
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
                case .colors: colors
                case .jump: jump
                case .notes: notes
                }
            }
            .tint(paper.accent)
            .presentationDetents([.medium, .large])
        }
    }

    private func toggleControls() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { focus.toggle() }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: { Glyph("chevron-left", 24).frame(width: 46, height: 44) }.accessibilityLabel("返回")
            Spacer()
            Button { store.toggle(book) } label: {
                Glyph(store.state.shelf.contains(book.i) ? "library" : "book-plus", 23)
                    .frame(width: 46, height: 44)
            }.accessibilityLabel("加入或移出书架")
            Button { togglePin() } label: {
                Glyph("bookmark", 22).frame(width: 46, height: 44)
                    .background(paper.accent.opacity(pin == nil ? 0 : 0.15), in: Circle())
            }.disabled(loading || failure != nil).accessibilityLabel(pin == nil ? "添加书签" : "取消书签")
            ShareLink(item: book.t) { Glyph("share-2", 23).frame(width: 46, height: 44) }.accessibilityLabel("分享书名")
            Menu {
                Button { sheet = .note } label: { Label("写笔记", image: "eb-square-pen") }.disabled(loading || failure != nil)
                Button { focus = true } label: { Label("专注阅读", image: "eb-maximize") }
                if book.isAlbum { Button("恢复整页") { zoomReset = UUID() } }
            } label: { Glyph("ellipsis", 23).frame(width: 46, height: 44) }.accessibilityLabel("更多")
        }.foregroundStyle(paper.accent).buttonStyle(.plain).frame(height: 50)
            .liquid(Capsule(), neutral: true).padding(.horizontal, 12)
    }

    private func tool(_ icon: String, _ title: String, _ panel: Panel) -> some View {
        Button {
            targetPercent = Double(progress)
            sheet = panel
        } label: {
            VStack(spacing: 4) {
                Glyph(icon, 22)
                Text(title).font(.system(size: 11))
            }.frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
    }

    private var footer: some View {
        HStack(spacing: 0) {
            tool("list", "目录", .contents)
            tool("notebook-pen", "笔记", .notes)
            tool("sliders-horizontal", "进度", .jump)
            tool("palette", "主题", .colors)
            tool(book.isAlbum ? "zoom-in" : "type", book.isAlbum ? "图页" : "文字", .settings)
        }
        .foregroundStyle(paper.accent).buttonStyle(.plain)
        .padding(.horizontal, 6).frame(height: 62)
        .liquid(Capsule(), neutral: true)
        .padding(.horizontal, 12).padding(.bottom, 10)
    }

    private var notes: some View {
        List {
            Button { sheet = .note } label: { Label("写笔记", image: "eb-square-pen") }
            ForEach(store.state.notes.filter { $0.i == book.i }, id: \.self) { mark in
                Button {
                    sheet = nil
                    if let content {
                        let doc = Contents(chapters: toc, chapter: content, migration: migration)
                        let point = doc.locate(mark, in: book)
                        request = Destination(chapter: point.0, anchor: point.1)
                    } else {
                        request = Destination(chapter: mark.ch)
                    }
                } label: {
                    Label(mark.text?.isEmpty == false ? mark.text ?? "" : mark.quote ?? "",
                          image: mark.pin == true ? "eb-bookmark" : "eb-quote")
                }
            }
        }.navigationTitle("笔记与书签").navigationBarTitleDisplayMode(.inline)
    }

    private var jump: some View {
        Form {
            Slider(value: $targetPercent, in: 0...100, step: 1)
            Button("跳至 \(Int(targetPercent))%") {
                guard let last = toc.last else { return }
                let at = Double(last.offset + last.n) * targetPercent / 100
                let index = toc.lastIndex { Double($0.offset) <= at } ?? 0
                let fraction = (at - Double(toc[index].offset)) / Double(max(1, toc[index].n))
                sheet = nil
                request = Destination(chapter: index, anchor: book.isAlbum ? 0 : min(1, max(0, fraction)))
            }
        }.navigationTitle("阅读进度").navigationBarTitleDisplayMode(.inline)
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
                        if index == ch { Spacer(); Glyph("book-open") }
                    }
                }
            }.onAppear { proxy.scrollTo(ch, anchor: .center) }
        }.navigationTitle("目录").navigationBarTitleDisplayMode(.inline)
    }

    private var colors: some View {
        Form {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                ForEach([0, 1, 3, 2, 4, 5, 6, 7], id: \.self) { i in
                    let sample = Paper.colors[i]
                    Button {
                        theme = i
                    } label: {
                        VStack(spacing: 6) {
                            Circle().fill(Color(rgb: sample.paper)).frame(width: 44, height: 44)
                                .overlay(Circle().stroke(.gray.opacity(0.35)))
                                .overlay { if theme == i { Glyph("check").foregroundStyle(Color(rgb: sample.ink)) } }
                            Text(sample.name).font(.caption)
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(theme == i ? .isSelected : [])
                }
            }.padding(.vertical, 10)
            LabeledContent("亮度") { Slider(value: $shade, in: 0...0.65).environment(\.layoutDirection, .rightToLeft) }
        }.navigationTitle("阅读主题").navigationBarTitleDisplayMode(.inline)
    }

    private var settings: some View {
        Form {
            if book.isAlbum {
                Button("恢复整页") { zoomReset = UUID(); sheet = nil }
                Text("双指缩放，拖动查看细节。")
            }
            if !book.isAlbum {
                Stepper("字号  \(Int(fontSize))", value: $fontSize, in: 14...34)
                Slider(value: $lineHeight, in: 1.4...2.4, step: 0.05)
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
        if delta == 0 { toggleControls(); return }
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
                    migration = doc.migration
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
