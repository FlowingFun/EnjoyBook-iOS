import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var store
    private var category: String { store.libraryCategory }
    @State private var sort = "推荐排序"
    @State private var scope = "全部"
    static let categories = ["全部","中国文学","外国文学","人文社科","科幻悬疑","古典与艺术"]

    private var matches: [Book] {
        let ordered = store.catalog.search(store.libraryQuery, sort: sort)
        guard category != "全部" || scope != "全部" else { return ordered }
        return ordered.filter { book in
            guard category == "全部" || book.cat == category else { return false }
            switch scope {
            case "绘本": return book.isAlbum || book.sub == "漫画绘本"
            case "轻读": return !book.isAlbum && (1...85000).contains(book.n ?? 0)
            case "TOP 100": return book.rank != nil
            case "外文": return (book.lang ?? "zh") != "zh"
            default: return true
            }
        }
    }
    private var hasOptions: Bool { sort != "推荐排序" || scope != "全部" }
    private var narrowed: Bool { category != "全部" || hasOptions || !store.libraryQuery.isEmpty }

    var body: some View {
        @Bindable var model = store
        let books = matches
        VStack(spacing: 0) {
            SearchHeader(library: true)
            HStack(spacing: 0) {
                CatalogMenu(selection: $model.libraryCategory, options: Self.categories, title: "全部图书", total: books.count)
                Spacer(minLength: 4)
                NavigationLink { CollectionList(kind: "chart") } label: {
                    Text("榜单").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                NavigationLink { AuthorsView() } label: {
                    Text("作者").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                options
            }
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Glacier.detail)
            .buttonStyle(.glacier)
            if hasOptions {
                HStack(spacing: 8) {
                    if scope != "全部" { filterTag(scope) { scope = "全部" } }
                    if sort != "推荐排序" { filterTag(sort) { sort = "推荐排序" } }
                    Spacer()
                }.padding(.bottom, 6)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 8).id("start")
                        if books.isEmpty {
                            ContentUnavailableView {
                                Label("没有匹配的图书", image: "eb-search")
                            } actions: {
                                if narrowed {
                                    Button(action: reset) { Text("查看全部图书").padding(12).icePill(true).contentShape(Capsule()) }
                                        .buttonStyle(.glacierSurface)
                                }
                            }
                        } else {
                            BookGrid(books: books)
                        }
                    }.padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: [category, scope, sort, store.libraryQuery]) {
                    proxy.scrollTo("start", anchor: .top)
                }
            }
        }
        .padding(.horizontal, 18)
    }

    private var options: some View {
        Menu {
            Section("筛选") {
                Picker("筛选", selection: $scope) {
                    ForEach(["全部","TOP 100","绘本","外文","轻读"], id: \.self) { Text($0) }
                }.pickerStyle(.inline)
            }
            Section("排序") {
                Picker("排序", selection: $sort) {
                    ForEach(["推荐排序","最新上架","篇幅最短"], id: \.self) { Text($0) }
                }.pickerStyle(.inline)
            }
            if narrowed { Button("重置书库", action: reset) }
        } label: {
            Glyph("sliders-horizontal", 18)
                .foregroundStyle(hasOptions ? Glacier.action : Glacier.ink)
                .frame(width: 34, height: 34)
                .background(hasOptions ? Color(rgb: 0xDDEEFF) : Color.white.opacity(0.7), in: Circle())
                .frame(width: 44, height: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("筛选与排序")
        .accessibilityValue(scope + "，" + sort)
    }

    private func filterTag(_ text: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: 5) {
                Text(text).font(.system(size: 13, weight: .medium))
                Glyph("x", 13)
            }.foregroundStyle(Glacier.action)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Color(rgb: 0xDDEEFF), in: Capsule())
                .padding(.vertical, 7).contentShape(Rectangle())
        }.buttonStyle(.glacier).accessibilityLabel("移除" + text)
    }

    private func reset() {
        store.libraryCategory = "全部"
        scope = "全部"
        sort = "推荐排序"
        store.libraryQuery = ""
    }
}

struct CatalogMenu: View {
    @Binding var selection: String
    let options: [String]
    let title: String
    let total: Int

    var body: some View {
        Menu {
            Picker("分类", selection: $selection) {
                ForEach(options, id: \.self) { Text($0 == "全部" ? title : $0).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selection == "全部" ? title : selection)
                    .font(.system(size: 20, weight: .bold)).foregroundStyle(Glacier.ink)
                Glyph("chevron-down", 15)
                Text("\(total)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Glacier.muted)
            }.lineLimit(1).minimumScaleFactor(0.82).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("分类，" + (selection == "全部" ? title : selection))
        .accessibilityValue("\(total)")
    }
}

struct RecentReadingView: View {
    @Environment(AccountStore.self) private var store

    var body: some View {
        let books = store.recent
        Group {
            if books.isEmpty {
                ContentUnavailableView {
                    Label("暂无阅读记录", image: "eb-history")
                } description: {
                    Text("打开图书后，可以在这里接着读。").foregroundStyle(Glacier.detail)
                } actions: {
                    BrowseLibraryButton()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(books) { book in
                            BookRow(book: book, progress: store.browsing.pos[book.i]?.pct ?? 0, resume: true)
                            if book.i != books.last?.i { Divider() }
                        }
                    }.padding(.horizontal, 18).frame(maxWidth: 760)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Glacier.background.ignoresSafeArea())
        .navigationTitle("最近阅读").navigationBarTitleDisplayMode(.inline)
    }
}

struct ShelfView: View {
    @Environment(AccountStore.self) private var store
    @State private var choosing = false
    @State private var selected: Set<String> = []
    @State private var confirmingRemoval = false

    var body: some View {
        let books = store.browsing.shelf.compactMap { store.book($0) }
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(choosing ? "已选 \(selected.count) 本" : "我的书架")
                    .font(.system(size: 20, weight: .bold)).monospacedDigit().minimumScaleFactor(0.76).lineLimit(1)
                Spacer(minLength: 0)
                if choosing {
                    Button {
                        selected = selected.count == books.count ? [] : Set(books.map(\.i))
                    } label: {
                        Text(selected.count == books.count ? "取消全选" : "全选")
                            .foregroundStyle(Glacier.action).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    Button { confirmingRemoval = true } label: {
                        Text("移出").foregroundStyle(selected.isEmpty ? Glacier.muted : Glacier.error)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .disabled(selected.isEmpty).accessibilityLabel("移出书架")
                    .confirmationDialog("将选中的 \(selected.count) 本书移出书架？", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                        Button("移出书架", role: .destructive) {
                            store.change { $0.shelf.removeAll { selected.contains($0) } }
                            endSelection()
                        }
                        Button("取消", role: .cancel) {}
                    } message: { Text("阅读进度、笔记和书签都会保留。") }
                } else {
                    NavigationLink { RecentReadingView() } label: {
                        HStack(spacing: 5) { Glyph("history", 16); Text("最近阅读") }
                            .foregroundStyle(Glacier.detail).frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
                if !books.isEmpty {
                    Button {
                        selected.removeAll()
                        choosing.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            if !choosing { Glyph("list-checks", 16) }
                            Text(choosing ? "取消" : "选择")
                        }.foregroundStyle(Glacier.action).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                }
            }.font(.system(size: 14, weight: .medium)).lineLimit(1).buttonStyle(.glacier).padding(.vertical, 8)
            if books.isEmpty {
                ContentUnavailableView {
                    Label("书架还是空的", image: "eb-book-open")
                } description: {
                    Text("在图书详情页加入书架，也可以长按封面收藏。")
                } actions: { BrowseLibraryButton() }
            } else {
                ScrollView {
                    BookGrid(books: books, selection: choosing ? $selected : nil)
                        .padding(.top, 4).padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 18)
        .onChange(of: store.browsing.shelf) {
            selected.formIntersection(store.browsing.shelf)
            if books.isEmpty { endSelection() }
        }
        // Reading store.tab outside selection mode would rebuild the entire
        // shelf (including the ID-to-book lookup) on every dock switch.
        .onChange(of: choosing ? store.tab : 2) { _, tab in
            if tab != 2 { endSelection() }
        }
        .onDisappear { endSelection() }
    }

    private func endSelection() {
        confirmingRemoval = false
        selected.removeAll()
        choosing = false
    }
}

struct NotesView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    @State private var pendingDeletion: Mark?
    private var matches: [Mark] {
        let notes = store.browsing.notes
        guard !query.isEmpty else { return notes }
        return notes.filter { mark in
            let title = store.book(mark.i ?? "")?.t
            return [title, mark.heading, mark.text, mark.quote].compactMap { $0 }
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        Group {
            if store.browsing.notes.isEmpty {
                ContentUnavailableView {
                    VStack(spacing: 20) {
                        Glyph("book-open", 48).foregroundStyle(Color(rgb: 0x60AAFF))
                        Text("还没有笔记").font(.title3.bold())
                    }
                } description: {
                    Text("阅读时选中文字，就能摘录或写下想法。").foregroundStyle(Glacier.detail)
                } actions: { BrowseLibraryButton() }
                .background(Glacier.background.ignoresSafeArea())
            }
            else {
                let visible = matches
                VStack(spacing: 0) {
                    CatalogSearchField(prompt: "搜索书名、笔记或摘录", query: $query)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                    List {
                        ForEach(visible, id: \.self) { mark in
                            let book = store.book(mark.i ?? "")
                            let title = book?.t ?? "暂不可用的图书"
                            Button {
                                if let book { store.open(book, at: mark) }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label(title, image: mark.pin == true ? "eb-bookmark" : "eb-quote").font(.headline)
                                    if let heading = mark.heading, !heading.isEmpty { Text(heading).font(.caption).foregroundStyle(Glacier.detail) }
                                    if let quote = mark.quote, !quote.isEmpty {
                                        Text(quote).foregroundStyle(Glacier.detail).lineLimit(5)
                                    }
                                    if let text = mark.text, !text.isEmpty { Text(text).foregroundStyle(Glacier.ink) }
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6).contentShape(Rectangle())
                            }.buttonStyle(.glacier).disabled(book == nil)
                            .swipeActions(allowsFullSwipe: false) {
                                Button("删除", role: .destructive) {
                                    pendingDeletion = mark
                                }
                            }
                        }
                    }
                    .overlay {
                        if visible.isEmpty {
                            ContentUnavailableView {
                                Label("没有匹配的笔记", image: "eb-search")
                            } description: {
                                Text("试试书名、摘录或笔记里的关键词。")
                            } actions: {
                                Button { query = "" } label: {
                                    Text("清空搜索").padding(.horizontal, 18).frame(height: 44).icePill(true)
                                }.buttonStyle(.glacierSurface)
                            }
                        }
                    }
                    .scrollDismissesKeyboard(.immediately)
                    .scrollContentBackground(.hidden)
                }.background(Glacier.background.ignoresSafeArea())
            }
        }
        .alert("删除这条记录？", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), presenting: pendingDeletion) { mark in
            Button("删除", role: .destructive) { store.change { $0.notes.removeAll { $0 == mark } } }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("同步后，其他设备也会删除这条记录。") }
        .navigationTitle("读书笔记").navigationBarTitleDisplayMode(.inline)
    }
}

struct SearchResults: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        let books = store.catalog.search(store.query)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Text("搜索结果").font(.system(size: 20, weight: .bold)).foregroundStyle(Glacier.title)
                Text(String(books.count)).monospacedDigit().foregroundStyle(Glacier.detail)
                Spacer()
                Button { store.browse(search: store.query) } label: {
                    HStack(spacing: 5) { Glyph("sliders-horizontal", 16); Text("在书库筛选") }
                        .foregroundStyle(Glacier.action).frame(minHeight: 44).contentShape(Rectangle())
                }
            }.font(.system(size: 14, weight: .medium)).buttonStyle(.glacier)
            if books.isEmpty {
                ContentUnavailableView {
                    Label("没有匹配的图书", image: "eb-search")
                } description: { Text("试试更短的书名、作者或标签。") }
                actions: {
                    Button { store.query = "" } label: { Text("清空搜索").padding(12).icePill(true).contentShape(Capsule()) }
                        .buttonStyle(.glacierSurface)
                }
            } else { BookGrid(books: books) }
        }.padding(.bottom, 20)
    }
}
