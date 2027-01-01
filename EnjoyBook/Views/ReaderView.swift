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
    @AppStorage("paragraphGap") private var paragraphGap = true
    @AppStorage("readerIndent") private var indent = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("readerDay") private var dayPaper = 0
    @AppStorage("readerNight") private var nightPaper = 2
    @AppStorage("readerAutomatic") private var autoNight = false
    @AppStorage("readerTexture") private var texture = 0
    @State private var patterns = false
    @AppStorage("theme") private var theme = 0
    @AppStorage("readerFace") private var face: ReaderFace = UserDefaults.standard.bool(forKey: "serif") ? .song : .system
    @State private var excerptFeedback = 0
    @State private var showingExcerpt = false
    @FocusState private var writing: Bool
    @FocusState private var searchingText: Bool
    @AppStorage("scroll") private var scroll = false
    @AppStorage("shade") private var shade = 0.0

    @State private var initialPreferences: ReaderPreferences?
    @State private var toc: [ChapterInfo] = []
    @State private var content: Chapter?
    @State private var buffer = ReadingWindow()
    @State private var warming: Task<Void, Never>?
    @State private var slow = false
    @State private var enteringBackwards = false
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
    @State private var originalQuote = ""
    @State private var confirmDiscard = false
    @State private var tocQuery = ""
    @State private var pinFeedback = 0
    @State private var request = Destination()
    @State private var migration: Contents.Migration?
    @State private var targetPercent = 0.0
    @State private var zoomReset = UUID()

    @State private var capture = ScrollCapture()
    @State private var highlights: [Int:[Mark]] = [:]
    @State private var trail = ReadingTrail()
    @State private var focusRange: NSRange?
    @State private var textOffset: Int?
    @State private var jumpID = UUID()
    @State private var draftPassage: Passage?
    @State private var draftChapter: Int?
    @State private var editingMark: Mark?
    @State private var lineStyle = 0
    @State private var initialStyle = 0
    @State private var confirmDelete = false
    @State private var selectedExcerpt = ""
    @State private var selectedHeading = ""
    @State private var searchTerm = ""
    @State private var searchHistory: [String] = []
    @State private var searchResults: [BookHit] = []
    @State private var searchCursor: [Int]?
    @State private var searchMessage = ""
    @State private var searching = false
    @State private var searchTask: Task<Void,Never>?
    @State private var reachedEnd = false
    @State private var limitAlert = false
    @State private var showPrevious = false

    private var links: ReaderLinks {
        ReaderLinks(layout: pages, chapter: ch,
                    preceding: scroll ? buffer.cached(ch - 1, metrics)?.pages : nil,
                    following: scroll ? buffer.cached(ch + 1, metrics)?.pages : nil,
                    marks: highlights, focusRange: focusRange, offset: textOffset, jump: jumpID,
                    chapterCount: toc.count, night: paper.night, mono: paper.eink, capture: capture,
                    choose: choose, edit: editMark, move: scrolled)
    }

    private func updateMarks() {
        highlights = Dictionary(grouping: store.state.notes.filter { $0.i == book.i && $0.passage != nil }, by: \.ch)
    }
    private func layoutFor(_ chapter: Int) -> Pages? {
        chapter == ch ? pages : buffer.cached(chapter, metrics)?.pages
    }
    private func scrolled(_ chapter: Int, _ offset: Int, _ atEnd: Bool) {
        guard scroll, !loading, let layout = layoutFor(chapter) else { return }
        let changed = chapter != ch
        if changed, let ready = buffer.cached(chapter, metrics) {
            pages = layout
            content = ready.source.chapter
            ch = chapter
            prefetch()
        }
        if changed || textOffset != offset { focusRange = nil; showPrevious = false }
        reachedEnd = atEnd
        textOffset = offset
        ratio = reachedEnd && chapter == toc.count - 1 ? 1 : layout.fraction(offset)
        page = layout.index(at: ratio)
        save()
    }

    private func rememberPlace() {
        if scroll { capture.save() }
        trail.remember(.init(chapter: ch, ratio: ratio, offset: textOffset))
        showPrevious = true
    }

    private func jumpBack() {
        guard let origin = trail.origin else { return }
        sheet = nil
        focus = true
        request = Destination(chapter: origin.chapter, anchor: origin.ratio, offset: origin.offset, returning: true)
    }

    private func openMark(_ mark: Mark) {
        var chapter = mark.ch, anchor = mark.r
        if let content {
            let doc = Contents(chapters: toc, chapter: content, migration: migration)
            (chapter, anchor) = doc.locate(mark, in: book)
        }
        navigate(Destination(chapter: chapter, anchor: anchor, passage: mark.passage,
                             offset: toc.indices.contains(chapter) && mark.toc == toc[chapter].toc ? mark.bodyOffset : nil))
    }
    private func resetDraft() {
        quote = ""
        thought = ""
        originalQuote = ""
        editingMark = nil
        draftPassage = nil
        draftChapter = nil
        lineStyle = 0
        initialStyle = 0
        writing = false
    }
    private func editMark(_ mark: Mark) {
        guard sheet == nil || sheet == .notes else { return }
        editingMark = mark
        draftChapter = mark.ch
        draftPassage = mark.passage
        thought = mark.text ?? ""
        quote = mark.quote ?? ""
        originalQuote = quote
        lineStyle = mark.inkStyle ?? 0
        initialStyle = lineStyle
        sheet = .note
    }
    private func choose(_ chapter: Int, _ anchor: Passage, _ selection: String, _ action: ReaderLinks.Action) {
        guard !loading, toc.indices.contains(chapter), sheet == nil else { return }
        switch action {
        case .lookup:
            searchTerm = String(selection.unicodeScalars.prefix(80))
            sheet = .search
            findText()
        case .share:
            selectedHeading = toc[chapter].heading
            selectedExcerpt = selection
            sheet = .share
        case .note, .excerpt:
            if let existing = highlights[chapter]?.first(where: { $0.passage == anchor }) {
                editMark(existing)
                return
            }
            draftChapter = chapter
            draftPassage = anchor
            annotate(selection, quick: action == .excerpt)
        }
    }

    private var lineStyles: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { style in
                Button { lineStyle = style } label: {
                    VStack(spacing: 4) {
                        Text(["实线","虚线","双线"][style]).font(.subheadline)
                        Canvas { context, size in
                            let color = paper.eink ? Color.gray : [Color.blue,.orange,.teal][style]
                            for y in (style == 2 ? [CGFloat(1), 4] : [CGFloat(2.5)]) {
                                var path = Path()
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: size.width, y: y))
                                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, dash: style == 1 ? [5, 3] : []))
                            }
                        }.frame(width: 36, height: 5)
                    }.padding(10).frame(maxWidth: .infinity)
                        .background(paper.accent.opacity(lineStyle == style ? 0.18 : 0.04), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(paper.accent.opacity(lineStyle == style ? 1 : 0.15)))
                }.buttonStyle(.glacier).accessibilityAddTraits(lineStyle == style ? .isSelected : [])
            }
        }
    }

    private func findText(more: Bool = false) {
        let term = searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, term.unicodeScalars.count <= 80 else {
            searchMessage = "请输入 1 至 80 个字符"
            return
        }
        searchTask?.cancel()
        let cursor = more ? searchCursor : nil
        if !more { searchResults = []; searchCursor = nil }
        searching = true
        searchMessage = ""
        searchHistory = Array(([term] + searchHistory.filter { $0 != term }).prefix(8))
        searchTask = Task { @MainActor in
            do {
                struct Query: Encodable { let term: String; let start: [Int]? }
                let data = try JSONEncoder().encode(Query(term: term, start: cursor))
                let result: BookMatches = try await api.fetch("book/\(book.i)/search", method: "POST", body: data)
                try Task.checkCancellation()
                searchResults += result.hits
                searchCursor = result.next
                searchMessage = searchResults.isEmpty ? "本书没有匹配的内容" : ""
            } catch {
                guard !Task.isCancelled else { return }
                searchMessage = error.localizedDescription
            }
            searching = false
        }
    }

    private var searchPanel: some View {
        VStack {
            HStack {
                Glyph("search", 17)
                TextField("搜本书正文", text: Binding(get: { searchTerm }, set: { value in setSearch(value) }))
                    .focused($searchingText).autocorrectionDisabled().submitLabel(.search).onSubmit { searchingText = false; findText() }
                if !searchTerm.isEmpty {
                    Button { setSearch(""); searchingText = true } label: { Glyph("x", 16).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("清空搜索")
                }
                Button { searchingText = false; findText() } label: {
                    Text("搜索").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.disabled(searching || searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(.horizontal, 14).frame(height: 46).background(paper.accent.opacity(0.08), in: Capsule())
                .padding(.horizontal, 18)
            if searching { ProgressView().padding(6) }
            if !searchMessage.isEmpty { Text(searchMessage).font(.callout).foregroundStyle(paper.accent) }
            List {
                if searchTerm.isEmpty && !searchHistory.isEmpty {
                    Section {
                        ForEach(searchHistory, id: \.self) { term in
                            Button(term) { searchTerm = term; Task { await Task.yield(); findText() } }
                        }
                    } header: { HStack { Text("本次阅读搜索"); Spacer(); Button("清空") { searchHistory = [] } } }
                }
                ForEach(searchResults) { hit in
                    Button {
                        navigate(Destination(chapter: hit.ch, offset: hit.offset, match: hit.match))
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            if toc.indices.contains(hit.ch) { Text(toc[hit.ch].heading).font(.caption).foregroundStyle(paper.accent) }
                            (Text(hit.before) + Text(hit.match).bold().foregroundColor(paper.accent) + Text(hit.after)).font(.body).lineLimit(4)
                        }.padding(.vertical, 4)
                    }
                }
                if searchCursor != nil { Button("更多结果") { findText(more: true) }.disabled(searching) }
            }
        }.scrollDismissesKeyboard(.interactively)
            .navigationTitle("书内搜索").navigationBarTitleDisplayMode(.inline)
            .onDisappear { searchTask?.cancel(); searching = false }
    }

    private func exitReader() {
        if scroll { capture.save() }
        dismiss()
    }
    private func setSearch(_ value: String) {
        searchTask?.cancel()
        searchTerm = value
        searching = false
        searchResults = []
        searchCursor = nil
        searchMessage = ""
    }
    private var endOfBook: Bool {
        hasPage && !loading && ch == toc.count - 1 && (book.isAlbum || (scroll ? reachedEnd : page == pages.ranges.count - 1))
    }

    private struct Destination: Equatable {
        var id = UUID()
        var chapter: Int?
        var anchor = 0.0
        var pageTurn = false
        var withdrawn = false
        var passage: Passage?
        var offset: Int?
        var match: String?
        var returning = false
    }
    private enum Panel: Int, Identifiable {
        case contents, note, settings, colors, jump, notes, search, share, info
        var id: Int { rawValue }
    }
    private var book: Book { reading.book }
    private var paper: Paper { Paper(size: fontSize, lineHeight: lineHeight, bold: bold, indent: indent, theme: theme, face: face, scrolling: scroll, paragraphGap: paragraphGap) }
    private var heading: String { toc.indices.contains(ch) ? toc[ch].heading : book.t }
    private var progress: Int {
        guard toc.indices.contains(ch), let last = toc.last else { return 0 }
        if book.isAlbum { return Int((Double(ch + 1) * 100 / Double(toc.count)).rounded()) }
        if ch == toc.count - 1 && (scroll ? ratio >= 0.999 : page == pages.ranges.count - 1) { return 100 }
        let value = Double(toc[ch].offset) + Double(toc[ch].n) * ratio
        return Int(value * 100 / Double(max(1, last.offset + last.n)))
    }

    private var viewport: some View {
        GeometryReader { geometry in
            ZStack {
                if let failure, !hasPage {
                    ContentUnavailableView {
                        Label("暂时无法打开", image: "eb-book-open")
                    } description: {
                        Text(failure)
                    } actions: {
                        Button("重试") { request.id = UUID() }
                    }
                } else if loading && !hasPage { ProgressView() }
                else if let plate {
                    PlateView(image: plate, size: geometry.size, turn: turn).id(zoomReset)
                } else if pages.ranges.indices.contains(page) {
                    if scroll {
                        PageView(viewport: geometry.size, text: pages.text, scroll: true, ratio: ratio,
                                 selectionChanged: { _ in }, links: links,
                                 turn: { if focus { turn($0) } else { toggleControls() } })
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                    } else {
                        PageSpread(pages: pages, page: page,
                                   previous: page == 0 ? buffer.cached(ch - 1, metrics)?.pages : nil,
                                   next: page + 1 == pages.ranges.count ? buffer.cached(ch + 1, metrics)?.pages : nil,
                                   enteringBackwards: enteringBackwards, focus: focus, paper: paper,
                                   texture: texture, margin: margin,
                                   links: links, turn: { [source = pages, origin = page] delta in
                            // A delayed recognizer must never act on the replacement page.
                            guard source === pages, origin == page else { return }
                            turn(delta)
                        })
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .onChange(of: geometry.size, initial: true) { _, value in size = value }
        }

    }

    private var pageFooter: some View {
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
            else if showPrevious && trail.origin != nil {
                Button("返回原进度") { jumpBack() }.foregroundStyle(paper.accent)
                Button { showPrevious = false } label: { Glyph("x", 12).frame(width: 36, height: 36) }
                    .accessibilityLabel("关闭返回提示")
            } else if endOfBook {
                Button("全书完 · 返回") { exitReader() }
            } else if !book.isAlbum && (scroll ? reachedEnd : page == pages.ranges.count - 1) {
                Button("下一章 ›") { turn(1) }
            }
            Spacer()
            Button("\(progress)%") { toggleControls() }
        }
        .frame(height: 36).opacity(focus && hasPage ? 1 : 0).accessibilityHidden(!focus || !hasPage).disabled(!focus || loading || failure != nil)
    }

    private func readerPanel(_ panel: Panel) -> some View {
        NavigationStack {
            Group {
                switch panel {
                case .contents: contents
                case .note: editor
                case .settings: settings
                case .colors: colors
                case .jump: jump
                case .notes: notes
                case .info: BookDetail(book: book)
                case .search: searchPanel
                case .share: ExcerptPanel(title: book.t, chapter: selectedHeading, excerpt: selectedExcerpt)
                }
            }
            .buttonStyle(.glacier)
            .scrollContentBackground(.hidden)
            .background(paper.background.ignoresSafeArea())
            .toolbarColorScheme(panelScheme, for: .navigationBar)
            .foregroundStyle(Color(uiColor: paper.ink))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SheetCloseButton(inToolbar: true) {
                        if panel == .note && draftChanged { confirmDiscard = true }
                        else { sheet = nil }
                    }
                }
            }
        }
        // A sheet owns its UIKit appearance, even when the reader underneath
        // already uses a dark paper. Update it while the picker is still open.
        .environment(\.inkButtons, paper.eink)
        .environment(\.colorScheme, panelScheme)
        .preferredColorScheme(panelScheme)
        .presentationBackground(paper.background)
        .tint(paper.accent)
        .presentationCornerRadius(paper.eink ? 12 : nil)
        .interactiveDismissDisabled(panel == .note && draftChanged)
        .alert("放弃这条未保存的笔记？", isPresented: $confirmDiscard) {
            Button("继续编辑", role: .cancel) {}
            Button("放弃", role: .destructive) {
                thought = ""
                quote = ""
                sheet = nil
            }
        }
        .scrollIndicators(.hidden)
        .presentationDragIndicator(.hidden)
        .presentationDetents([.height(panel == .jump ? 290 : panel == .settings ? 616 : 505), .large])
        .presentationBackgroundInteraction(.disabled)
    }

    private var readingSurface: some View {
        VStack(spacing: 0) {
            Button { toggleControls() } label: {
                Text(page == 0 && !book.isAlbum && !scroll ? book.t : heading).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 42)
            }
            .opacity(focus ? 1 : 0).disabled(!focus).accessibilityHidden(!focus)
            viewport
            pageFooter
        }
        .buttonStyle(.glacier)
        .font(.system(size: 12).monospacedDigit())
        .foregroundStyle(paper.runningInk)
        .padding(.horizontal, book.isAlbum ? 6 : margin)
        .padding(.top, 14)
        .frame(maxWidth: book.isAlbum ? .infinity : 830)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            if !focus || !hasPage {
                GeometryReader { proxy in
                    header(compact: proxy.size.width < 390)
                }.frame(height: 50).padding(.top, 14).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if !focus && hasPage {
                footer.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if hasPage {
                if let failure {
                    HStack {
                        Text(failure).lineLimit(2).foregroundStyle(Color(uiColor: paper.ink))
                        Button("重试") { request.id = UUID() }
                        Button("取消") { self.failure = nil }
                    }.font(.footnote).padding(12).readerBar(paper).padding(.bottom, 84)
                } else if showingExcerpt {
                    Text("已保存摘录").font(.subheadline).foregroundStyle(Color(uiColor: paper.ink))
                        .padding(12).readerBar(paper).padding(.bottom, focus ? 8 : 84).allowsHitTesting(false)
                } else if loading && slow {
                    ProgressView().controlSize(.small).padding(8).readerBar(paper)
                        .padding(.bottom, focus ? 4 : 84).allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.glacier)
        .environment(\.inkButtons, paper.eink)
        .tint(paper.accent)
        .background {
            paper.surface(texture: texture).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { capture.dismissSelection() }
        }
        .overlay { Color.black.opacity(shade).ignoresSafeArea().allowsHitTesting(false) }
        .preferredColorScheme(autoNight ? nil : (paper.night ? .dark : .light))
    }

    var body: some View {
        readingSurface
        .onChange(of: systemScheme, initial: true) { _, scheme in
            if autoNight { theme = scheme == .dark ? nightPaper : dayPaper }
        }
        .onChange(of: autoNight) { _, enabled in
            if enabled { theme = systemScheme == .dark ? nightPaper : dayPaper }
        }
        .accessibilityAction(.escape) { exitReader() }
        .task(id: excerptFeedback) {
            guard showingExcerpt else { return }
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            showingExcerpt = false
        }
        .task(id: jumpID) {
            guard focusRange != nil || showPrevious else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            focusRange = nil
            // Keep the jump itself available in the More menu.
            if !UIAccessibility.isVoiceOverRunning { showPrevious = false }
        }
        .task(id: metrics) { await reflow() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            warming?.cancel()
            if !loading { buffer.keep(around: ch, radius: 0) }
        }
        .onAppear { restorePreferences(); updateMarks() }
        .onChange(of: sheet) { _, panel in
            searchingText = false
            if panel != nil {
                capture.dismissSelection()
                showingExcerpt = false
            }
        }
        .onChange(of: store.state.notes) { updateMarks() }
        .onChange(of: phase) { _, value in
            if value != .active && scroll { capture.save() }
        }
        .alert("已达到 2000 条记录上限，请先清理笔记或书签", isPresented: $limitAlert) { Button("知道了") {} }
        .task(id: request) { [request] in
            guard !Task.isCancelled else { return }
            if request.withdrawn {
                // A rotation during the pending turn may have skipped reflow.
                if buffer.cached(ch, metrics) == nil { await reflow() }
                return
            }
            await load(request)
        }
        .task(id: phase) { await countTime() }
        .onDisappear {
            if scroll { capture.save() }
            warming?.cancel()
            searchTask?.cancel()
            buffer.clear()
            syncPreferences()
            Task { await store.flush() }
        }
        .sheet(item: $sheet, onDismiss: {
            if sheet == nil { resetDraft() }
            syncPreferences()
        }) { panel in
            readerPanel(panel)
        }
    }

    private var panelScheme: ColorScheme { paper.night ? .dark : .light }

    private var preferences: ReaderPreferences {
        ReaderPreferences(size: fontSize, line: lineHeight, margin: margin, face: face, bold: bold,
                          indent: indent, scroll: scroll, theme: theme, texture: texture,
                          day: dayPaper, night: nightPaper, automatic: autoNight, paragraphGap: paragraphGap)
    }

    private func restorePreferences() {
        guard initialPreferences == nil else { return }
        var values = preferences
        values.restore(store.state.prefs)
        fontSize = min(32, max(15, values.size))
        lineHeight = values.line
        margin = values.margin
        face = values.face
        bold = values.bold
        indent = values.indent
        paragraphGap = values.paragraphGap
        scroll = values.scroll
        dayPaper = values.day
        nightPaper = values.night
        autoNight = values.automatic
        theme = autoNight ? (systemScheme == .dark ? nightPaper : dayPaper) : values.theme
        texture = values.texture
        initialPreferences = preferences
    }

    private func syncPreferences() {
        guard let baseline = initialPreferences, baseline != preferences else { return }
        let current = preferences
        store.change { current.writeChanges(since: baseline, into: &$0.prefs) }
        initialPreferences = current
    }

    private func toggleControls() {
        if capture.dismissSelection() { return }
        showingExcerpt = false
        focusRange = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { focus.toggle() }
    }

    private func header(compact: Bool) -> some View {
        HStack(spacing: 0) {
            Button { exitReader() } label: { Glyph("chevron-left", 24).frame(width: 46, height: 44) }.accessibilityLabel("返回")
            Text(heading).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading).clipped()
            Button { store.toggle(book) } label: {
                Glyph(store.state.shelf.contains(book.i) ? "library" : "book-plus", 23)
                    .frame(width: 46, height: 44)
            }.accessibilityLabel(store.state.shelf.contains(book.i) ? "移出书架" : "加入书架")
                .sensoryFeedback(.selection, trigger: store.state.shelf.contains(book.i))
            Button { togglePin() } label: {
                Glyph("bookmark", 22).frame(width: 46, height: 44)
                    .background(paper.accent.opacity(pin == nil ? 0 : 0.15), in: Circle())
            }.disabled(loading || failure != nil).accessibilityLabel(pin == nil ? "添加书签" : "取消书签")
                .sensoryFeedback(.selection, trigger: pinFeedback)
            if !compact {
                ShareLink(item: book.t) { Glyph("share-2", 23).frame(width: 46, height: 44) }.accessibilityLabel("分享书名")
            }
            Menu {
                Button { sheet = .info } label: { Label("图书详情", systemImage: "info.circle") }
                if compact { ShareLink(item: book.t) { Label("分享书名", image: "eb-share-2") } }
                Button { sheet = .note } label: { Label("写笔记", image: "eb-square-pen") }.disabled(loading || failure != nil)
                if !book.isAlbum {
                    Button { sheet = .search } label: { Label("书内搜索", systemImage: "magnifyingglass") }
                }
                if trail.origin != nil { Button("返回原进度") { jumpBack() } }
                Button { focus = true } label: { Label("专注阅读", image: "eb-maximize") }
                if book.isAlbum { Button("恢复整页") { zoomReset = UUID() } }
            } label: { Glyph("ellipsis", 23).frame(width: 46, height: 44) }.accessibilityLabel("更多")
        }.foregroundStyle(paper.toolbarInk).buttonStyle(.glacier).frame(height: 50)
            .readerBar(paper).padding(.horizontal, 12)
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
        .foregroundStyle(paper.toolbarInk).buttonStyle(.glacier)
        .padding(.horizontal, 6).frame(height: 62)
        .readerBar(paper)
        .padding(.horizontal, 12).padding(.bottom, 10)
    }

    private var notes: some View {
        List {
            Button { sheet = .note } label: { Label("写笔记", image: "eb-pen-line").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
            if !store.state.notes.contains(where: { $0.i == book.i }) {
                Text("本书还没有笔记").foregroundStyle(paper.accent)
            }
            ForEach(store.state.notes.filter { $0.i == book.i }, id: \.self) { mark in
                Button { openMark(mark) } label: {
                    let title = [mark.text, mark.quote, mark.heading].compactMap { $0 }.first { !$0.isEmpty }
                    Label(title ?? "第 \(mark.ch + 1) 章", image: mark.pin == true ? "eb-bookmark" : "eb-quote")
                        .lineLimit(3).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .swipeActions(allowsFullSwipe: false) {
                    if mark.pin != true { Button("编辑") { editMark(mark) }.tint(.blue) }
                    Button("删除", role: .destructive) { store.change { $0.notes.removeAll { $0 == mark } } }
                }
                .contextMenu {
                    if mark.pin != true { Button("编辑笔记") { editMark(mark) } }
                    if let value = mark.quote, !value.isEmpty {
                        Button("分享书摘") { selectedHeading = mark.heading ?? heading; selectedExcerpt = value; sheet = .share }
                    }
                }
            }
        }.navigationTitle("笔记与书签").navigationBarTitleDisplayMode(.inline)
    }

    private var soughtPosition: Destination {
        guard let last = toc.last else { return Destination(chapter: ch) }
        let at = Double(last.offset + last.n) * targetPercent / 100
        let index = toc.lastIndex { Double($0.offset) <= at } ?? 0
        let fraction = (at - Double(toc[index].offset)) / Double(max(1, toc[index].n))
        return Destination(chapter: index, anchor: book.isAlbum ? 0 : min(1, max(0, fraction)))
    }

    private var jump: some View {
        let index = soughtPosition.chapter ?? ch
        return ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text(toc.indices.contains(index) ? toc[index].heading : heading).lineLimit(1)
                    Spacer()
                    Text("\(Int(targetPercent))%").monospacedDigit()
                }.font(.system(size: 16, weight: .medium))
                Slider(value: $targetPercent, in: 0...100, step: 1) { editing in
                    if !editing { navigate(soughtPosition) }
                }.tint(paper.sliderTint).accessibilityLabel("全书进度")
                if !book.isAlbum {
                    stepRow("章", detail: "第 \(ch + 1) / \(toc.count) 章", first: ch == 0, last: ch + 1 >= toc.count) {
                        navigate(Destination(chapter: ch + $0))
                    }
                }
                if !scroll || book.isAlbum {
                    let detail = book.isAlbum ? "\(ch + 1) / \(toc.count) 页" : "本章 \(page + 1) / \(pages.ranges.count) 页"
                    stepRow("页", detail: detail, first: ch == 0 && page == 0,
                            last: ch + 1 >= toc.count && (book.isAlbum || page + 1 >= pages.ranges.count)) {
                        sheet = nil
                        turn($0)
                    }
                }
            }.padding(.horizontal, 20).padding(.vertical, 12).font(.system(size: 14))
        }.navigationTitle("阅读进度").navigationBarTitleDisplayMode(.inline)
    }

    private func stepRow(_ unit: String, detail: String, first: Bool, last: Bool, move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Button { move(-1) } label: { stepLabel("上一" + unit) }.disabled(first)
            Text(detail).lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
                .frame(maxWidth: .infinity).foregroundStyle(paper.accent)
            Button { move(1) } label: { stepLabel("下一" + unit) }.disabled(last)
        }
    }

    private func stepLabel(_ text: String) -> some View {
        Text(text).fontWeight(.medium).frame(width: 70, height: 44)
            .background(paper.accent.opacity(0.09), in: Capsule()).contentShape(Capsule())
    }

    private func navigate(_ destination: Destination) {
        rememberPlace()
        sheet = nil
        focus = true
        request = destination
    }

    private var contents: some View {
        let key = tocQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = toc.indices.filter { key.isEmpty || toc[$0].label.localizedCaseInsensitiveContains(key) }
        return ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if toc.count > 12 {
                    HStack(spacing: 9) {
                        Glyph("search", 17)
                        TextField("搜索章节", text: $tocQuery, prompt: Text("搜索章节").foregroundColor(paper.accent))
                            .focused($searchingText).onSubmit { searchingText = false }
                            .submitLabel(.search).autocorrectionDisabled()
                        if !tocQuery.isEmpty {
                            Button { tocQuery = ""; searchingText = true } label: { Glyph("x", 16).frame(width: 44, height: 44).contentShape(Rectangle()) }
                                .accessibilityLabel("清空")
                        }
                    }
                    .padding(.leading, 15).padding(.trailing, 6).frame(height: 44)
                    .background(paper.accent.opacity(0.08), in: Capsule()).padding(.horizontal, 18).padding(.top, 4)
                }
                if toc.count > 12 {
                    HStack {
                        Button("首章") { if let i = matches.first { proxy.scrollTo(i, anchor: .top) } }
                        Spacer()
                        Button("当前章节") { tocQuery = ""; proxy.scrollTo(ch, anchor: .center) }
                        Spacer()
                        Button("末章") { if let i = matches.last { proxy.scrollTo(i, anchor: .bottom) } }
                    }.font(.subheadline).frame(height: 44).padding(.horizontal, 22)
                }
                List(matches, id: \.self) { index in
                    Button {
                        navigate(Destination(chapter: index))
                    } label: {
                        HStack {
                            let section = toc[index].label.range(of: #"^(第.{1,9}[卷部篇编]|卷[一二三四五六七八九十0-9])"#, options: .regularExpression) != nil
                            Text(toc[index].label).fontWeight(index == ch || section ? .semibold : .regular)
                                .padding(.leading, section ? 0 : 10)
                            Spacer(minLength: 4)
                            if index == ch { Glyph("book-open", 18) }
                        }.frame(minHeight: 32).contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(index == ch ? .isSelected : [])
                    .listRowBackground(index == ch ? paper.accent.opacity(0.12) : paper.accent.opacity(0.035))
                }
                .overlay {
                    if matches.isEmpty { Text("没有匹配的章节").foregroundStyle(paper.accent) }
                }
                .scrollDismissesKeyboard(.immediately)
                .onAppear { proxy.scrollTo(ch, anchor: .center) }
                .onChange(of: key) {
                    if key.isEmpty { proxy.scrollTo(ch, anchor: .center) }
                    else if let first = matches.first { proxy.scrollTo(first, anchor: .top) }
                }
            }
        }
        .onDisappear { tocQuery = "" }
        .navigationTitle("目录").navigationBarTitleDisplayMode(.inline)
    }

    private func pickerRow(_ name: String, _ value: Binding<Bool>, _ first: String, _ second: String) -> some View {
        HStack {
            Text(name).frame(width: 42, alignment: .leading)
            Picker(name, selection: value) {
                Text(first).tag(false)
                Text(second).tag(true)
            }.pickerStyle(.segmented)
        }.frame(minHeight: 42)
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        HStack {
            Text(name).frame(width: 42, alignment: .leading)
            Slider(value: value, in: range, step: step).tint(paper.sliderTint).accessibilityLabel(name)
            Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))))
                .foregroundStyle(paper.accent).monospacedDigit().frame(width: 44, alignment: .trailing)
        }.frame(minHeight: 38)
    }

    private func fontButton(_ option: ReaderFace) -> some View {
        let chosen = face == option
        return Button { face = option } label: {
            HStack(spacing: 5) {
                Text(option.label)
                    .font(option.postScriptName.map { Font.custom($0, size: 16) } ?? .system(size: 16))
                    .lineLimit(1).minimumScaleFactor(0.78)
                if chosen { Glyph("check", 13) }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(Color(uiColor: paper.ink))
            .background(paper.accent.opacity(chosen ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(paper.accent.opacity(chosen ? 0.9 : 0.14), lineWidth: chosen ? 1.5 : 1))
            .contentShape(Rectangle())
        }.buttonStyle(.glacier).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var fontPicker: some View {
        HStack(alignment: .top) {
            Text("字体").frame(width: 42, height: 44, alignment: .leading)
            VStack(spacing: 8) {
                fontButton(.system)
                HStack { fontButton(.hei); fontButton(.song) }
                HStack { fontButton(.kai); fontButton(.xiaoWei) }
            }
        }
    }

    private func spacingRow(_ name: String, _ value: Binding<Double>, start: Double, step: Double) -> some View {
        let level = Binding<Double>(
            get: { min(6, max(0, ((value.wrappedValue - start) / step).rounded())) },
            set: { value.wrappedValue = start + step * $0 }
        )
        let labels = name == "边距" ? (0...6).map { String(12 + $0 * 4) } : ["最小", "较小", "偏小", "标准", "偏大", "较大", "最大"]
        return HStack {
            Text(name).frame(width: 42, alignment: .leading)
            Slider(value: level, in: 0...6, step: 1).tint(paper.sliderTint)
                .accessibilityLabel(name).accessibilityValue(labels[Int(level.wrappedValue)])
            Text(labels[Int(level.wrappedValue)]).foregroundStyle(paper.accent)
                .frame(width: 44, alignment: .trailing)
        }.frame(minHeight: 38)
    }

    private var settings: some View {
        ScrollView {
            VStack(spacing: 9) {
                if book.isAlbum {
                    Button("恢复整页") { zoomReset = UUID(); sheet = nil }
                    Text("双击放大或恢复整页，也可双指缩放。")
                } else {
                    slider("字号", $fontSize, 15...32, 1)
                    spacingRow("行距", $lineHeight, start: 1.4, step: 0.15)
                    spacingRow("边距", $margin, start: 12, step: 4)
                    fontPicker
                    pickerRow("字重", $bold, "标准", "加深")
                    pickerRow("首行", $indent, "顶格", "缩进")
                    pickerRow("段距", $paragraphGap, "紧凑", "舒展")
                }
                Divider().padding(.vertical, 6)
                HStack {
                    Button { sheet = .colors } label: {
                        HStack { Glyph("palette", 17); Text("阅读主题") }
                    }
                    Spacer()
                    if !book.isAlbum {
                        Button {
                            if scroll { capture.save() }
                            scroll.toggle()
                            focus = true
                            sheet = nil
                        } label: {
                            HStack {
                                Glyph(scroll ? "book-open" : "scroll-text", 17)
                                Text(scroll ? "切换到翻页阅读" : "切换到滚动阅读")
                            }
                        }
                    }
                }.font(.system(size: 14)).frame(minHeight: 40)
            }.font(.system(size: 15)).padding(20)
        }.navigationTitle(book.isAlbum ? "图页" : "文字排版").navigationBarTitleDisplayMode(.inline)
    }

    private func choosePaper(_ index: Int) {
        if index == 2 || index == 7 { nightPaper = index } else { dayPaper = index }
        theme = index
    }

    private var colors: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    Glyph("sun-dim")
                    Slider(value: Binding(get: { 1 - shade }, set: { shade = 1 - $0 }), in: 0.35...1, step: 0.01)
                        .tint(paper.sliderTint).accessibilityLabel("阅读界面亮度")
                    Glyph("sun")
                    Text((1 - shade).formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                }
                Picker("主题选项", selection: $patterns) {
                    Text("纸色").tag(false)
                    Text("纹理").tag(true)
                }.pickerStyle(.segmented)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 13), count: 4), spacing: 12) {
                    ForEach(patterns ? Array(PaperTexture.names.indices) : [0, 1, 3, 2, 4, 5, 6, 7], id: \.self) { i in
                        sample(i)
                    }
                }
                Divider()
                HStack {
                    Button {
                        autoNight = false
                        choosePaper(paper.night ? dayPaper : nightPaper)
                    } label: {
                        HStack { Glyph(paper.night ? "sun" : "moon", 17); Text(paper.night ? "日间模式" : "夜间模式") }
                    }
                    Spacer()
                    Toggle("跟随系统", isOn: $autoNight).fixedSize()
                }
            }.font(.system(size: 14)).padding(20)
        }.navigationTitle("阅读主题").navigationBarTitleDisplayMode(.inline)
    }

    private func sample(_ index: Int) -> some View {
        let selected = patterns ? texture == index : theme == index
        let swatch = Paper.colors[patterns ? theme : index]
        return Button {
            if patterns { texture = index }
            else {
                if autoNight && ((index == 2 || index == 7) != (systemScheme == .dark)) { autoNight = false }
                choosePaper(index)
            }
        } label: {
            VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 10).fill(Color(rgb: swatch.paper))
                    .frame(height: 44)
                    .overlay {
                        if patterns { PaperTexture(pattern: index, preview: true, night: paper.night) }
                        else { Text("文").font(.custom("SourceHanSerifCN-Medium", size: 20)).foregroundStyle(Color(rgb: swatch.ink)) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? paper.accent : .gray.opacity(0.3), lineWidth: selected ? 2 : 1))
                    .overlay(alignment: .bottomTrailing) {
                        if selected { Glyph("check", 11).foregroundStyle(paper.background).padding(2).background(paper.accent, in: Circle()).padding(4) }
                    }
                Text(patterns ? PaperTexture.names[index] : swatch.name).font(.caption)
                    .fontWeight(selected ? .semibold : .regular)
            }
        }.buttonStyle(.glacier).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func annotate(_ selection: String, quick: Bool) {
        guard !loading, toc.indices.contains(ch), sheet == nil else { return }
        quote = selection
        originalQuote = selection
        thought = ""
        if quick && !tooLong {
            guard addNote(false) else { resetDraft(); return }
            resetDraft()
            quote = ""
            originalQuote = ""
            showingExcerpt = true
            excerptFeedback += 1
        } else {
            sheet = .note
        }
    }

    private var draftChanged: Bool { thought != (editingMark?.text ?? "") || quote != originalQuote || lineStyle != initialStyle }
    private var tooLong: Bool { quote.unicodeScalars.count > 4000 || thought.unicodeScalars.count > 4000 }
    private var blankDraft: Bool {
        quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        thought.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var editor: some View {
        Form {
            Section("摘录") { TextField("摘录", text: $quote, prompt: Text("长按正文选文，或在此输入").foregroundColor(paper.accent), axis: .vertical).lineLimit(1...5) }
            Section("笔记") { TextField("笔记", text: $thought, prompt: Text("写下你的想法").foregroundColor(paper.accent), axis: .vertical).lineLimit(4...10).focused($writing) }
            if draftPassage != nil { Section("划线样式") { lineStyles } }
            if let mark = editingMark {
                Button("删除笔记和划线", role: .destructive) { confirmDelete = true }
                    .confirmationDialog("删除这条笔记和划线？", isPresented: $confirmDelete) {
                        Button("删除", role: .destructive) {
                            store.change { $0.notes.removeAll { $0 == mark } }
                            sheet = nil
                        }
                    }
            }
            if store.state.notes.count >= 2000 && editingMark == nil {
                Text("已达到 2000 条记录上限，请先清理笔记或书签。").foregroundStyle(paper.accent)
            }
            if tooLong { Text("摘录和笔记各限 4000 字，请缩短后保存。").foregroundStyle(paper.accent) }
        }.navigationTitle(editingMark == nil ? "写笔记" : "编辑笔记").navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear { originalQuote = quote; writing = !tooLong && editingMark == nil }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("保存") {
                    guard addNote(false) else { return }
                    sheet = nil
                    quote = ""
                    thought = ""
                }.disabled(blankDraft || tooLong)
            }
        }
    }

    private var pin: Mark? {
        store.state.notes.first {
            $0.i == book.i && $0.pin == true && $0.ch == ch &&
            (book.isAlbum || (scroll ? abs($0.r - ratio) < 0.001 : pages.index(at: $0.r) == page))
        }
    }

    private func togglePin() {
        pinFeedback += 1
        if let pin { store.change { $0.notes.removeAll { $0 == pin } } }
        else { addNote(true) }
    }

    @discardableResult private func addNote(_ pin: Bool) -> Bool {
        let index = pin ? ch : (draftChapter ?? ch)
        guard toc.indices.contains(index) else { return false }
        if store.state.notes.count >= 2000 && editingMark == nil { limitAlert = true; return false }
        let location = pin ? nil : draftPassage
        let offset = location?.offset ?? textOffset
        let fraction = location.map { layoutFor(index)?.fraction($0.offset) ?? ratio } ?? ratio
        var note = editingMark ?? Mark(ch: index, r: fraction, joined: true, toc: toc[index].toc,
                                        i: book.i, heading: toc[index].heading, pin: pin, bodyOffset: offset)
        note.text = pin ? "书签 · \(progress)%" : thought
        note.quote = pin ? "" : quote
        note.passage = location
        note.inkStyle = location == nil ? nil : lineStyle
        store.change { state in
            if let editingMark, let old = state.notes.firstIndex(of: editingMark) {
                state.notes[old] = note
            } else if !state.notes.contains(note) { state.notes.insert(note, at: 0) }
        }
        return true
    }

    private func save() {
        guard !loading, failure == nil, toc.indices.contains(ch), store.reading?.id == reading.id else { return }
        let mark = Mark(ch: ch, r: ratio, joined: true, toc: toc[ch].toc, pct: progress,
                        at: Int(Date.now.timeIntervalSince1970 * 1000), bodyOffset: textOffset)
        store.change { $0.pos[book.i] = mark }
    }

    private var metrics: Typesetting { Typesetting(paper: paper, size: size) }
    private var hasPage: Bool { plate != nil || !pages.ranges.isEmpty }

    private func prepare(_ index: Int, _ settings: Typesetting, initial: Chapter? = nil,
                         priority: TaskPriority = .userInitiated) async throws -> RenderedChapter {
        let book = book, api = api
        return try await buffer.prepare(index, metrics: settings, priority: priority) {
            try await ChapterSource.fetch(index, book: book, api: api, initial: initial)
        }
    }

    private func prefetch() {
        warming?.cancel()
        buffer.keep(around: ch)
        let center = ch, settings = metrics
        let direction = enteringBackwards ? -1 : 1
        let missing = [center + direction, center - direction].filter {
            toc.indices.contains($0) && buffer.cached($0, settings) == nil
        }
        guard !missing.isEmpty else { warming = nil; return }
        warming = Task {
            // Allow the current page to reach the display first.
            do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
            for index in missing {
                guard !Task.isCancelled, center == ch, settings == metrics else { return }
                // A failed speculative fetch must not replace the visible chapter or
                // trigger an account change. A real page turn will retry it.
                _ = try? await prepare(index, settings, priority: .utility)
            }
        }
    }

    private func reflow() async {
        guard hasPage, !loading, size.width > 60, size.height > 60 else { return }
        let index = ch, settings = metrics
        do {
            try await Task.sleep(for: .milliseconds(90))
            guard !loading, ch == index, settings == metrics else { return }
            let result = try await prepare(index, settings)
            try Task.checkCancellation()
            guard !loading, ch == index, settings == metrics else { return }
            pages = result.pages
            page = pages.index(at: ratio)
            plate = result.plate
            prefetch()
        } catch { /* The old page remains valid if another reflow supersedes us. */ }
    }

    private func turn(_ delta: Int) {
        if delta == 0 { toggleControls(); return }
        if loading {
            // A boundary turn has not moved the visible page yet. More input in
            // the same direction is coalesced. The opposite input undoes just
            // this turn, including before SwiftUI starts its request task.
            if request.pageTurn, request.chapter == ch - delta, hasPage {
                request.withdrawn = true
                loading = false
                slow = false
                prefetch()
            }
            return
        }
        failure = nil
        showingExcerpt = false
        focusRange = nil
        showPrevious = false
        focus = true
        quote = ""
        if !book.isAlbum && !scroll && pages.ranges.indices.contains(page + delta) {
            enteringBackwards = delta < 0 && !paper.eink && !reduceMotion
            page += delta
            ratio = pages.starts[page]
            textOffset = max(0, pages.ranges[page].location - pages.header)
            save()
        } else if toc.indices.contains(ch + delta) {
            let index = ch + delta
            let anchor = delta < 0 && !book.isAlbum ? 1.0 : 0.0
            // Commit in the same gesture transaction so a warm boundary never
            // springs back to the origin while waiting for SwiftUI's next task.
            if let ready = buffer.cached(index, metrics) {
                display(ready, at: index, anchor: anchor, pageTurn: true)
                save()
                prefetch()
            } else {
                // Reserve the turn now, not in the next SwiftUI update.
                loading = true
                request = Destination(chapter: index, anchor: anchor, pageTurn: true)
            }
        }
    }

    private func display(_ result: RenderedChapter, at index: Int, anchor: Double, pageTurn: Bool) {
        // The spread animates its page offsets. Keep labels, loading state,
        // nonadjacent jumps and the initial opening out of that animation.
        let slide = pageTurn && hasPage && !scroll && !book.isAlbum && !paper.eink && !reduceMotion
        var swap = Transaction(animation: nil)
        swap.disablesAnimations = !slide
        withTransaction(swap) {
            enteringBackwards = slide && index < ch
            content = result.source.chapter
            plate = result.plate
            pages = result.pages
            ch = index
            ratio = anchor
            textOffset = result.pages.bodyPosition(at: anchor)
            focusRange = nil
            reachedEnd = scroll && anchor >= 1
            jumpID = UUID()
            page = result.pages.index(at: anchor)
            loading = false
            slow = false
            if book.isAlbum { zoomReset = UUID() }
        }
    }

    private func load(_ target: Destination) async {
        warming?.cancel()
        loading = true
        slow = false
        failure = nil
        let delay = Task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            if request == target && loading { slow = true }
        }
        defer { delay.cancel() }
        do {
            var initial: Chapter?
            var index = target.chapter ?? reading.mark?.ch ?? 0
            var anchor = target.anchor
            if let count = book.pages, count > 0 {
                if target.chapter == nil && book.i == "930085" && book.revision == 74 && reading.mark?.toc != 74 {
                    let removed = [80,151,252,303,354].filter { $0 < index }.count
                    index -= removed
                }
                index = min(count - 1, max(0, index))
                if toc.isEmpty {
                    toc = (0..<count).map { n in
                        let title = "第 \(n + 1) 页"
                        return ChapterInfo(heading: title, label: title, offset: n, n: 1, toc: book.revision, bodyStart: nil)
                    }
                }
            } else {
                if target.chapter == nil {
                    let query = reading.mark.map { "?ch=\($0.ch)" } ?? ""
                    let doc: Contents = try await api.fetch("book/\(book.i)/toc" + query)
                    guard !doc.chapters.isEmpty else { throw ServiceError.corrupt }
                    toc = doc.chapters
                    migration = doc.migration
                    (index, anchor) = doc.locate(reading.mark, in: book)
                    if doc.chapter.ch == index { initial = doc.chapter }
                }
            }
            guard toc.indices.contains(index) else { throw ServiceError.corrupt }
            while size.width <= 60 || size.height <= 60 { try await Task.sleep(for: .milliseconds(16)) }
            try Task.checkCancellation()
            guard request == target else { return }
            while true {
                let settings = metrics
                let result = try await prepare(index, settings, initial: initial)
                try Task.checkCancellation()
                guard request == target else { return }
                if metrics != settings { continue }
                let layout = result.pages
                let initialMark = target.chapter == nil ? reading.mark : nil
                let linked = target.passage ?? initialMark?.passage
                var range = linked?.resolve(in: layout.bodyText)
                var offset = range?.location ?? target.offset
                if offset == nil && initialMark?.toc == toc[index].toc && initialMark?.ch == index {
                    offset = initialMark?.bodyOffset
                }
                if let term = target.match, let start = offset,
                   start >= 0, start <= layout.bodyText.length - term.utf16.count {
                    let r = NSRange(location: start, length: term.utf16.count)
                    if layout.bodyText.substring(with: r) == term { range = r }
                }
                if let offset, offset <= layout.bodyText.length && offset >= 0 { anchor = layout.fraction(offset) }
                display(result, at: index, anchor: anchor, pageTurn: target.pageTurn)
                focusRange = range
                if let offset, offset >= 0, offset <= layout.bodyText.length { textOffset = offset }
                if target.returning { trail.clear(); showPrevious = false }
                break
            }
            save()
            prefetch()
        } catch {
            guard !Task.isCancelled, request == target else { return }
            if case ServiceError.http(401) = error { store.sessionExpired(); return }
            failure = error.localizedDescription
            if !hasPage { focus = false }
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

private struct Typesetting: Equatable, Sendable {
    let paper: Paper
    let size: CGSize
}

private struct ChapterSource: Sendable {
    var chapter: Chapter?
    var images: [Int: ReaderImage] = [:]
    var plate: ReaderImage?

    static func fetch(_ index: Int, book: Book, api: APIClient, initial: Chapter?) async throws -> Self {
        if book.isAlbum {
            let bytes = try await api.data("volume/\(book.i)/\(index)")
            try Task.checkCancellation()
            guard let image = UIImage(data: bytes) else { throw ServiceError.corrupt }
            return Self(plate: ReaderImage(image.preparingForDisplay() ?? image))
        }
        let chapter: Chapter
        if let initial { chapter = initial }
        else { chapter = try await api.fetch("book/\(book.i)/ch/\(index)") }
        guard chapter.ch == index else { throw ServiceError.corrupt }
        let artwork = try await loadIllustrations(chapter.images ?? []) { image in
            try Task.checkCancellation()
            let data: Data
            if let path = image.path { data = try await api.data(path) }
            else if let bytes = Data(base64Encoded: image.base64 ?? "") { data = bytes }
            else { throw ServiceError.corrupt }
            guard let decoded = UIImage(data: data) else { throw ServiceError.corrupt }
            return ReaderImage(decoded)
        }
        return Self(chapter: chapter, images: artwork)
    }
}

private struct RenderedChapter: Sendable {
    let source: ChapterSource
    let pages: Pages
    let plate: UIImage?
}

// One window per open book. Only current and adjacent chapters remain in memory.
// An in-flight prefetch is promoted when a page turn awaits that same task.
@MainActor @Observable private final class ReadingWindow {
    private final class Slot {
        let source: Task<ChapterSource, Error>
        var metrics: Typesetting?
        var rendered: Task<RenderedChapter, Error>?
        var generation = 0
        init(_ task: Task<ChapterSource, Error>) { source = task }
        func cancel() {
            source.cancel()
            rendered?.cancel()
        }
    }
    @ObservationIgnored private var slots: [Int: Slot] = [:]
    private var ready: [Int: RenderedChapter] = [:]

    func cached(_ index: Int, _ metrics: Typesetting) -> RenderedChapter? {
        guard let result = ready[index], slots[index]?.metrics == metrics else { return nil }
        return result
    }

    func keep(around index: Int, radius: Int = 1) {
        for key in Array(slots.keys) where abs(index - key) > radius {
            ready[key] = nil
            slots.removeValue(forKey: key)?.cancel()
        }
    }

    func clear() {
        for slot in slots.values { slot.cancel() }
        ready.removeAll()
        slots.removeAll()
    }

    func prepare(_ index: Int, metrics: Typesetting, priority: TaskPriority,
                 load: @escaping @Sendable () async throws -> ChapterSource) async throws -> RenderedChapter {
        try Task.checkCancellation()
        let slot: Slot
        if let existing = slots[index] { slot = existing }
        else {
            slot = Slot(Task.detached(priority: priority) { try await load() })
            slots[index] = slot
        }
        if let hit = cached(index, metrics) { return hit }
        if slot.metrics != metrics {
            ready[index] = nil
            slot.rendered?.cancel()
            slot.generation += 1
            slot.metrics = metrics
            let fetch = slot.source
            slot.rendered = Task.detached(priority: priority) {
                let source = try await fetch.value
                try Task.checkCancellation()
                let pages = source.chapter.map {
                    Pages($0, images: source.images, paper: metrics.paper, size: metrics.size)
                } ?? Pages()
                let plate = source.plate?.display(on: metrics.paper)
                try Task.checkCancellation()
                guard plate != nil || !pages.ranges.isEmpty else { throw ServiceError.corrupt }
                return RenderedChapter(source: source, pages: pages, plate: plate)
            }
        }
        let generation = slot.generation
        guard let task = slot.rendered else { throw ServiceError.corrupt }
        do {
            let result = try await task.value
            guard slots[index] === slot, generation == slot.generation else { throw CancellationError() }
            // A speculative fetch and the reader can await the same slot.
            if ready[index] == nil { ready[index] = result }
            return result
        } catch {
            if slots[index] === slot && generation == slot.generation { slots[index] = nil }
            throw error
        }
    }
}

private struct ExcerptPanel: View {
    let title: String
    let chapter: String
    let excerpt: String
    @State private var card: Image?
    private var message: String { excerpt + "\n\n——《" + title + "》 · " + chapter }
    private var artwork: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("“").font(.system(size: 58, weight: .bold, design: .serif)).frame(height: 30)
                .foregroundStyle(Color(rgb: 0x4175A4))
            Text(excerpt.prefix(240).split(whereSeparator: { $0.isNewline }).joined(separator: " ") + (excerpt.count > 240 ? "…" : ""))
                .font(.custom("SourceHanSerifCN-Medium", size: 20)).lineSpacing(10)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("《" + title + "》").font(.headline).lineLimit(3)
            Text(chapter).font(.subheadline).lineLimit(3).foregroundStyle(Color(rgb: 0x465967))
            Text("海盐阅读").font(.caption.weight(.medium)).tracking(3).foregroundStyle(Color(rgb: 0x4175A4))
        }
        .foregroundStyle(Color(rgb: 0x192A38)).padding(30).frame(width: 340, alignment: .leading)
        .background(LinearGradient(colors: [Color(rgb: 0xE6F4FE), .white, Color(rgb: 0xF6EFE6)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .light)
    }
    var body: some View {
        VStack(spacing: 16) {
            ScrollView {
                if let card { card.resizable().scaledToFit().frame(maxWidth: 340).clipShape(RoundedRectangle(cornerRadius: 16)) }
                if excerpt.count > 240 { Text("图片仅展示前 240 字，分享文字可发送完整摘录。").font(.caption) }
            }
            HStack(spacing: 32) {
                ShareLink(item: message) { Text("分享文字") }
                if let card { ShareLink(item: card, preview: SharePreview(title, image: card)) { Text("分享图片") } }
            }.frame(minHeight: 48)
        }.padding(.horizontal, 20).navigationTitle("分享书摘").navigationBarTitleDisplayMode(.inline)
            .task {
                let renderer = ImageRenderer(content: artwork)
                renderer.scale = 2
                if let image = renderer.uiImage { card = Image(uiImage: image) }
            }
    }
}
