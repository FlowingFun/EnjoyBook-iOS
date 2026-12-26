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
        VStack(spacing: 6) {
            SearchHeader()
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
        }.padding(.horizontal, 18)
    }
}

struct ShelfView: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        let books = store.shelfRecent ? store.recent : store.state.shelf.compactMap { store.book($0) }
        ScrollView {
            HStack {
                Chip(text: "我的书架  \(store.state.shelf.count)", selected: !store.shelfRecent) { store.shelfRecent = false }
                Chip(text: "最近阅读  \(store.recent.count)", selected: store.shelfRecent) { store.shelfRecent = true }
                Spacer()
            }.padding(.vertical, 16)
            if books.isEmpty {
                ContentUnavailableView {
                    Label(store.shelfRecent ? "暂无阅读记录" : "书架还是空的", image: "eb-book-open")
                } actions: { Button("逛逛书库") { store.select(1) }.padding(12).icePill(true) }
            }
            BookGrid(books: books)
        }.padding(.horizontal, 18)
    }
}

struct NotesView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    var body: some View {
        Group {
            if store.state.notes.isEmpty { ContentUnavailableView { Label("还没有笔记与书签", image: "eb-notebook-pen") } }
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
