import SwiftUI

extension AccountStore {
    var searchResults: [Book] {
        guard !query.isEmpty else { return catalog.books }
        return catalog.books.filter { book in
            let fields = [book.t, book.a, book.sub, book.edition].compactMap { $0 } + (book.tags ?? [])
            return fields.joined(separator: " ").localizedCaseInsensitiveContains(query)
        }
    }
}

struct LibraryView: View {
    @Environment(AccountStore.self) private var store
    @State private var category = "全部"
    @State private var sort = "推荐排序"
    @State private var scope = "全部"
    private let categories = ["全部","中国文学","外国文学","人文社科","科幻悬疑","古典与艺术"]

    private var matches: [Book] {
        let filtered = store.searchResults.filter { book in
            guard category == "全部" || book.cat == category else { return false }
            switch scope {
            case "绘本": return book.isAlbum || book.sub == "漫画绘本"
            case "轻读": return !book.isAlbum && (1...85000).contains(book.n ?? 0)
            case "TOP 100": return book.rank != nil
            case "外文": return (book.lang ?? "zh") != "zh"
            default: return true
            }
        }
        return filtered.sorted { a, b in
            if sort == "篇幅最短" { return (a.n ?? Int.max) < (b.n ?? Int.max) }
            if sort == "推荐排序" {
                let foreign = (a.lang ?? "zh") != "zh"
                if foreign != ((b.lang ?? "zh") != "zh") { return !foreign }
                if a.rank != b.rank { return (a.rank ?? Int.max) < (b.rank ?? Int.max) }
            }
            return (a.added ?? 0) > (b.added ?? 0)
        }
    }
    var body: some View {
        let books = matches
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("书库").font(.system(size: 19, weight: .bold)).foregroundStyle(Glacier.ink)
                    Spacer()
                    NavigationLink("榜单") { CollectionList(kind: "chart") }
                    NavigationLink("作者") { AuthorsView() }
                }.font(.system(size: 14)).foregroundStyle(Glacier.detail)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { item in
                            Chip(text: item, selected: item == category) { category = item }
                        }
                    }
                }.scrollClipDisabled()
                HStack {
                    Text("共 \(books.count) 部").foregroundStyle(Glacier.detail)
                    Spacer()
                    Menu {
                        Picker("筛选", selection: $scope) {
                            ForEach(["全部","TOP 100","绘本","外文","轻读"], id: \.self) { Text($0) }
                        }
                    } label: {
                        HStack(spacing: 5) { Glyph("sliders-horizontal", 14); Text(scope == "全部" ? "筛选" : scope) }
                            .padding(.horizontal, 12).frame(height: 34).icePill(scope != "全部")
                    }
                    Menu {
                        Picker("排序", selection: $sort) {
                            ForEach(["推荐排序","最新上架","篇幅最短"], id: \.self) { Text($0) }
                        }
                    } label: {
                        HStack(spacing: 5) { Text(sort == "推荐排序" ? "排序" : sort); Glyph("chevron-down", 14) }
                            .padding(.horizontal, 12).frame(height: 34).icePill(sort != "推荐排序")
                    }
                }.font(.system(size: 13))
                if books.isEmpty { ContentUnavailableView { Label("没有匹配的图书", image: "eb-search") } }
                BookGrid(books: books, showCategory: true)
            }.padding(.bottom, 20)
        }.scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .top, spacing: 6) { SearchHeader() }
            .padding(.horizontal, 18)
    }
}

struct ShelfView: View {
    @Environment(AccountStore.self) private var store
    @State private var choosing = false
    @State private var selected: Set<String> = []
    var body: some View {
        let books = store.shelfRecent ? store.recent : store.state.shelf.compactMap { store.book($0) }
        ScrollView {
            HStack {
                Menu {
                    Button("我的书架") { store.shelfRecent = false }
                    Button("最近阅读") { store.shelfRecent = true }
                } label: {
                    HStack(spacing: 5) {
                        Text(store.shelfRecent ? "最近阅读" : "我的书架").font(.system(size: 20, weight: .bold))
                        Glyph("chevron-down", 14)
                    }.foregroundStyle(Glacier.ink)
                }.disabled(choosing)
                Spacer()
                if !store.shelfRecent && !books.isEmpty {
                    Button {
                        selected.removeAll()
                        choosing.toggle()
                    } label: {
                        HStack(spacing: 4) { Glyph("list-checks", 16); Text(choosing ? "取消" : "选择") }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Glacier.body)
                    }
                }
            }.padding(.vertical, 22)
            if books.isEmpty {
                ContentUnavailableView {
                    Label(store.shelfRecent ? "暂无阅读记录" : "书架还是空的", image: "eb-book-open")
                } actions: { Button("逛逛书库") { store.select(1) }.padding(12).icePill(true) }
            }
            if choosing {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 20)], spacing: 20) {
                    ForEach(books) { book in
                        Button {
                            if !selected.insert(book.i).inserted { selected.remove(book.i) }
                        } label: {
                            CoverImage(book: book).overlay(alignment: .bottomTrailing) {
                                Circle().fill(selected.contains(book.i) ? Glacier.action : .white)
                                    .frame(width: 25, height: 25)
                                    .overlay { if selected.contains(book.i) { Glyph("check").foregroundStyle(.white) } }
                                    .padding(6)
                            }
                        }.accessibilityLabel(book.t)
                    }
                }
                Button("移出书架（"+String(selected.count)+"）") {
                    store.change { $0.shelf.removeAll { selected.contains($0) } }
                    choosing = false
                }.disabled(selected.isEmpty).padding(14).icePill(true)
            } else { BookGrid(books: books) }
        }.padding(.horizontal, 22)
    }
}

struct NotesView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    var body: some View {
        Group {
            if store.state.notes.isEmpty {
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
                List {
                    ForEach(store.state.notes, id: \.self) { mark in
                        let book = store.book(mark.i ?? "")
                        let title = book?.t ?? "暂不可用的图书"
                        let fields = [title, mark.heading, mark.text, mark.quote].compactMap { $0 }
                        if query.isEmpty || fields.joined().localizedCaseInsensitiveContains(query) {
                            Button {
                                if let book { store.open(book, at: mark) }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label(title, image: mark.pin == true ? "eb-bookmark" : "eb-quote").font(.headline)
                                    Text(mark.heading ?? "").font(.caption).foregroundStyle(Glacier.detail)
                                    if let quote = mark.quote, !quote.isEmpty {
                                        Text(quote).foregroundStyle(Glacier.detail).lineLimit(5)
                                    }
                                    Text(mark.text ?? "").foregroundStyle(.primary)
                                }.padding(.vertical, 6)
                            }.disabled(book == nil)
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    store.change { $0.notes.removeAll { $0 == mark } }
                                }
                            }
                        }
                    }
                }.scrollContentBackground(.hidden).background(Glacier.background.ignoresSafeArea()).searchable(text: $query, prompt: "搜索书名、笔记或摘录")
            }
        }.navigationTitle("读书笔记").navigationBarTitleDisplayMode(.inline)
    }
}

struct SearchResults: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        let books = store.searchResults
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { store.query = "" } label: { HStack { Glyph("arrow-left", 16); Text("返回") } }
                Spacer()
                Button("浏览书库") { store.select(1) }
            }.font(.system(size: 14)).foregroundStyle(Glacier.detail)
            Text("搜索结果").font(.system(size: 25, weight: .bold)).foregroundStyle(Glacier.title)
            Text("“\(store.query)”　·　共 \(books.count) 项匹配").font(.footnote).foregroundStyle(Glacier.detail)
            if books.isEmpty { ContentUnavailableView { Label("没有匹配的图书", image: "eb-search") } }
            else { BookGrid(books: books) }
        }
    }
}
