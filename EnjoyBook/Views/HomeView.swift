import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let book = store.recent.first ?? store.catalog.books.first {
                    Button { store.open(book) } label: {
                        HStack(spacing: 22) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(store.recent.isEmpty ? "今日推荐" : "继续阅读")
                                    .font(.caption.bold()).foregroundStyle(.secondary)
                                Text(book.t).font(.title2.bold()).lineLimit(3)
                                Text(book.a ?? "").font(.subheadline)
                                if let pct = store.state.pos[book.i]?.pct {
                                    ProgressView(value: Double(pct), total: 100)
                                    Text("已读 \(pct)%").font(.caption.monospacedDigit())
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            CoverImage(book: book).frame(maxWidth: 112).rotationEffect(.degrees(5))
                        }.padding(24)
                        .background {
                            AsyncImage(url: store.client?.site.appending(path: book.cover)) { image in
                                image.resizable().scaledToFill().blur(radius: 32).opacity(0.3)
                            } placeholder: { Color.clear }
                        }
                        .background(.cyan.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 26))
                    }.buttonStyle(.plain)
                }
                Text("精选书单").font(.title3.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(store.catalog.collections ?? []) { list in
                            NavigationLink {
                                ScrollView { BookGrid(books: list.items.compactMap { store.book($0.i) }).padding() }
                                    .navigationTitle(list.title)
                            } label: {
                                Text(list.title).font(.subheadline.bold()).padding().background(.thinMaterial, in: Capsule())
                            }
                        }
                    }
                }
                Text("最近上架").font(.title3.bold())
                BookGrid(books: Array(store.catalog.books.sorted { ($0.added ?? 0) > ($1.added ?? 0) }.prefix(18)))
            }.padding(18).frame(maxWidth: 1040)
        }
        .background(LinearGradient(colors: [.cyan.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .navigationTitle("EnjoyBook")
        .toolbar {
            if store.account == nil { Button("登录") { store.login = true } }
        }
        .refreshable { await store.connect() }
    }
}
