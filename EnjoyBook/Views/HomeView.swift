import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var store
    @State private var chart = "top100"
    private let charts = [("top100","总榜"),("maodun","茅盾奖"),("short-reads","轻读"),("recent","新书")]
    private var topics: [CollectionInfo] { (store.catalog.collections ?? []).filter { $0.kind == "topic" } }
    private var featured: [Book] {
        let entries = store.catalog.collections?.first { $0.slug == chart }?.items ?? []
        return entries.prefix(4).compactMap { store.book($0.i) }
    }
    var body: some View {
        VStack(spacing: 6) {
            SearchHeader()
            ScrollView {
                if store.query.isEmpty {
                    VStack(alignment: .leading, spacing: 17) {
                        if let book = store.recent.first ?? store.catalog.books.first {
                            Recommendation(book: book)
                        }
                        HStack(spacing: 8) {
                            Button { store.select(1) } label: { shortcut("分类") }
                            NavigationLink { CollectionList(kind: "chart") } label: { shortcut("榜单") }
                            NavigationLink { CollectionList(kind: "topic") } label: { shortcut("书单") }
                            NavigationLink { AuthorsView() } label: { shortcut("作者") }
                        }.buttonStyle(.plain)
                        if !topics.isEmpty {
                            NavigationLink { CollectionList(kind: "topic") } label: { heading("精选书单", "全部 \(topics.count) 辑") }
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(topics) { topic in
                                        NavigationLink { CollectionPage(list: topic) } label: { TopicCard(list: topic) }
                                    }
                                }
                            }.scrollClipDisabled()
                        }
                        NavigationLink { CollectionList(kind: "chart") } label: { heading("榜单精选", "全部榜单") }
                        HStack {
                            ForEach(charts.indices, id: \.self) { index in
                                Chip(text: charts[index].1, selected: chart == charts[index].0) { chart = charts[index].0 }
                            }
                        }
                        BookGrid(books: featured, compact: true)
                        ForEach(["中国文学","外国文学","人文社科"], id: \.self) { item in
                            let books = store.catalog.books.filter { $0.cat == item }
                            NavigationLink {
                                ScrollView { BookGrid(books: books).padding() }.navigationTitle(item)
                            } label: { heading(item, "查看全部") }
                            BookGrid(books: Array(books.prefix(4)), compact: true)
                        }
                        Text("最近上架").font(.system(size: 19, weight: .bold))
                        BookGrid(books: Array(store.catalog.books.sorted { ($0.added ?? 0) > ($1.added ?? 0) }.prefix(12)))
                    }.padding(.bottom, 20)
                } else if store.searchResults.isEmpty {
                    ContentUnavailableView { Label("没有匹配的图书", image: "eb-search") }
                } else { BookGrid(books: store.searchResults, showCategory: true) }
            }.scrollDismissesKeyboard(.immediately).refreshable { await store.connect() }
        }.padding(.horizontal, 18)
    }

    private func shortcut(_ name: String) -> some View {
        HStack(spacing: 3) { Text(name); Glyph("chevron-right", 11).foregroundStyle(Glacier.muted) }
            .font(.system(size: 13)).frame(maxWidth: .infinity).frame(height: 32).icePill(false)
    }
    private func heading(_ name: String, _ link: String) -> some View {
        HStack(spacing: 3) {
            Text(name).font(.system(size: 19, weight: .bold)).foregroundStyle(Glacier.ink)
            Spacer()
            Text(link).font(.system(size: 13))
            Glyph("chevron-right", 12)
        }.foregroundStyle(Glacier.muted).padding(.top, 5)
    }
}

private struct Recommendation: View {
    @Environment(AccountStore.self) private var store
    let book: Book
    private var minutes: Int {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "EEE MMM dd yyyy"
        return (0..<7).reduce(0) { result, offset in
            let day = Calendar.current.date(byAdding: .day, value: -offset, to: Date.now) ?? .now
            return result + (store.state.days[date.string(from: day)] ?? 0)
        } / 60
    }

    var body: some View {
        let mark = store.state.pos[book.i]
        Button { store.open(book) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text((mark == nil ? "今日推荐" : "继续阅读") + "　·　本周 \(minutes) 分钟")
                        .font(.caption).foregroundStyle(Color(rgb: 0x4C5C59))
                    Text(book.t).font(.system(size: 21, weight: .bold)).lineLimit(2).foregroundStyle(Color(rgb: 0x273C3E))
                    Text((book.a ?? "") + (mark.map { "　已读 \($0.pct ?? 0)%" } ?? ""))
                        .font(.caption).foregroundStyle(Glacier.detail).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(mark == nil ? "开始阅读" : "接着读").font(.system(size: 14, weight: .semibold))
                        Glyph("arrow-right", 15)
                    }.padding(.horizontal, 15).frame(height: 36).icePill(true).padding(.top, 5)
                }.frame(maxWidth: .infinity, alignment: .leading)
                CoverImage(book: book).frame(width: 86).rotationEffect(.degrees(5)).padding(.trailing, 7)
                    .shadow(color: .black.opacity(0.20), radius: 9, y: 6)
            }.padding(.horizontal, 21).frame(minHeight: 171)
            .background {
                ZStack {
                    Color.white
                    AsyncImage(url: store.client?.site.appending(path: book.cover)) { image in
                        image.resizable().scaledToFill().blur(radius: 24).opacity(0.45)
                    } placeholder: { Color.clear }
                    LinearGradient(colors: [.white, .white.opacity(0.83), .white.opacity(0.12)], startPoint: .leading, endPoint: .trailing)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.plain)
    }
}

private struct TopicCard: View {
    let list: CollectionInfo
    @Environment(AccountStore.self) private var store
    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                ForEach(Array(list.items.indices.prefix(3).reversed()), id: \.self) { i in
                    if let book = store.book(list.items[i].i) {
                        CoverImage(book: book).frame(width: CGFloat(52 - i * 5)).offset(x: CGFloat(i * 19))
                    }
                }
            }.frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(list.title).font(.system(size: 16, weight: .bold)).foregroundStyle(Glacier.title).lineLimit(1)
                Text(list.subtitle ?? "").font(.system(size: 12)).lineLimit(2).foregroundStyle(Glacier.detail)
                Text("\(list.items.count) 部精选").font(.caption.bold()).foregroundStyle(Glacier.action)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).frame(width: 286, height: 112)
        .background(.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct CollectionList: View {
    @Environment(AccountStore.self) private var store
    let kind: String
    var body: some View {
        List((store.catalog.collections ?? []).filter { $0.kind == kind }) { list in
            NavigationLink { CollectionPage(list: list) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(list.title).font(.headline).foregroundStyle(Glacier.title)
                    Text(list.subtitle ?? "").font(.subheadline).foregroundStyle(Glacier.detail)
                }
            }
        }.navigationTitle(kind == "chart" ? "全部榜单" : "精选书单")
        .scrollContentBackground(.hidden).background(Glacier.background.ignoresSafeArea())
    }
}

struct CollectionPage: View {
    @Environment(AccountStore.self) private var store
    let list: CollectionInfo
    var body: some View {
        ScrollView { BookGrid(books: list.items.compactMap { store.book($0.i) }).padding() }
            .navigationTitle(list.title).background(Glacier.background.ignoresSafeArea())
    }
}

struct AuthorsView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    var body: some View {
        let groups = Dictionary(grouping: store.catalog.books, by: { $0.a ?? "未知作者" })
        let names = groups.keys.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }.sorted()
        List(names, id: \.self) { author in
            NavigationLink {
                ScrollView { BookGrid(books: groups[author] ?? []).padding() }.navigationTitle(author)
            } label: { LabeledContent(author, value: "\(groups[author]?.count ?? 0) 部") }
        }.navigationTitle("全部作者").searchable(text: $query, prompt: "搜索作者")
        .scrollContentBackground(.hidden).background(Glacier.background.ignoresSafeArea())
    }
}
