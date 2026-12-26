import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var store
    @State private var category = "全部"
    @State private var sort = "推荐排序"
    @State private var scope = "全部"
    private let categories = ["全部","中国文学","外国文学","人文社科","科幻悬疑","古典与艺术"]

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
        let books = matches
        VStack(spacing: 0) {
            SearchHeader(library: true)
            HStack(spacing: 0) {
                CatalogMenu(selection: $category, options: categories, title: "全部图书", total: books.count)
                Spacer(minLength: 4)
                NavigationLink("榜单") { CollectionList(kind: "chart") }
                    .frame(minWidth: 44, minHeight: 44)
                NavigationLink("作者") { AuthorsView() }
                    .frame(minWidth: 44, minHeight: 44)
                options
            }
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Glacier.detail)
            .buttonStyle(.plain)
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
                                if narrowed { Button("查看全部图书", action: reset).padding(12).icePill(true) }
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
                .padding(.vertical, 5).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("移除" + text)
    }

    private func reset() {
        category = "全部"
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
                    Button { store.select(1) } label: {
                        Text("逛逛书库").padding(12).icePill(true)
                    }.buttonStyle(.plain)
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
    var body: some View {
        let books = store.browsing.shelf.compactMap { store.book($0) }
        VStack(spacing: 0) {
            HStack {
                Text("我的书架").font(.system(size: 20, weight: .bold))
                Spacer()
                if !choosing {
                    NavigationLink { RecentReadingView() } label: {
                        HStack(spacing: 4) { Glyph("history", 16); Text("最近阅读") }
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(Glacier.detail)
                            .padding(.horizontal, 6).frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
                if !books.isEmpty {
                    Button {
                        selected.removeAll()
                        choosing.toggle()
                    } label: {
                        HStack(spacing: 4) { Glyph("list-checks", 16); Text(choosing ? "取消" : "选择") }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Glacier.body)
                    }
                }
            }.buttonStyle(.plain).frame(minHeight: 44).padding(.vertical, 8)
            ScrollView {
                shelfContent(books)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
            }
            if choosing {
                Button {
                    store.change { $0.shelf.removeAll { selected.contains($0) } }
                    selected.removeAll()
                    choosing = false
                } label: {
                    Text("移出书架（\(selected.count)）")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .icePill(!selected.isEmpty)
                }
                .buttonStyle(.plain).disabled(selected.isEmpty).padding(.vertical, 6)
            }
        }
        .padding(.horizontal, 18)
        .onDisappear { choosing = false; selected.removeAll() }
    }

    @ViewBuilder private func shelfContent(_ books: [Book]) -> some View {
        if books.isEmpty {
            ContentUnavailableView {
                Label("书架还是空的", image: "eb-book-open")
            } actions: { Button("逛逛书库") { store.select(1) }.padding(12).icePill(true) }
        } else if choosing {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 20)], spacing: 20) {
                ForEach(books) { book in
                    Button {
                        if !selected.insert(book.i).inserted { selected.remove(book.i) }
                    } label: {
                        CoverImage(book: book).overlay(alignment: .bottomTrailing) {
                            Circle().fill(selected.contains(book.i) ? Glacier.action : .white)
                                .frame(width: 25, height: 25)
                                .overlay(Circle().strokeBorder(Glacier.detail.opacity(0.28)))
                                .overlay { if selected.contains(book.i) { Glyph("check").foregroundStyle(.white) } }
                                .padding(6)
                        }
                    }.accessibilityLabel(book.t).accessibilityAddTraits(selected.contains(book.i) ? .isSelected : [])
                }
            }
        } else { BookGrid(books: books) }
    }
}

struct NotesView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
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
                } actions: { Button("逛逛书库") { store.select(1) }.padding(12).icePill(true) }
                .background(Glacier.background.ignoresSafeArea())
            }
            else {
                let visible = matches
                List {
                    ForEach(visible, id: \.self) { mark in
                        let book = store.book(mark.i ?? "")
                        let title = book?.t ?? "暂不可用的图书"
                        Button {
                            if let book { store.open(book, at: mark) }
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(title, image: mark.pin == true ? "eb-bookmark" : "eb-quote").font(.headline)
                                Text(mark.heading ?? "").font(.caption).foregroundStyle(Glacier.detail)
                                if let quote = mark.quote, !quote.isEmpty {
                                    Text(quote).foregroundStyle(Glacier.detail).lineLimit(5)
                                }
                                if let text = mark.text, !text.isEmpty { Text(text).foregroundStyle(Glacier.ink) }
                            }.padding(.vertical, 6)
                        }.buttonStyle(.plain).disabled(book == nil)
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                store.change { $0.notes.removeAll { $0 == mark } }
                            }
                        }
                    }
                }
                .overlay {
                    if visible.isEmpty { ContentUnavailableView.search(text: query) }
                }
                .scrollDismissesKeyboard(.immediately)
                .scrollContentBackground(.hidden).background(Glacier.background.ignoresSafeArea()).searchable(text: $query, prompt: "搜索书名、笔记或摘录")
            }
        }.navigationTitle("读书笔记").navigationBarTitleDisplayMode(.inline)
    }
}

struct SearchResults: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        let books = store.catalog.search(store.query)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { store.query = "" } label: { HStack { Glyph("arrow-left", 16); Text("返回") } }
                Spacer()
                Button("浏览书库") { store.libraryQuery = store.query; store.select(1) }
            }.font(.system(size: 14)).foregroundStyle(Glacier.detail)
            Text("搜索结果").font(.system(size: 25, weight: .bold)).foregroundStyle(Glacier.title)
            Text("“\(store.query)”　·　共 \(books.count) 项匹配").font(.footnote).foregroundStyle(Glacier.detail)
            if books.isEmpty {
                ContentUnavailableView {
                    Label("没有匹配的图书", image: "eb-search")
                } actions: {
                    Button("清空搜索") { store.query = "" }.padding(12).icePill(true)
                }
            }
            else { BookGrid(books: books) }
        }
    }
}
