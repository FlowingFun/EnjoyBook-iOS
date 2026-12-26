import SwiftUI

struct MainTabView: View {
    @Environment(AccountStore.self) private var store

    var body: some View {
        @Bindable var model = store
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("首页", systemImage: "house") }
            NavigationStack { LibraryView() }
                .tabItem { Label("书库", systemImage: "books.vertical") }
            NavigationStack { ShelfView() }
                .tabItem { Label("书架", systemImage: "bookmark") }
            NavigationStack { NotesView() }
                .tabItem { Label("笔记", systemImage: "note.text") }
            NavigationStack { SettingsView() }
                .tabItem { Label("我", systemImage: "person") }
        }
        .overlay {
            if store.catalog.books.isEmpty && !store.login {
                if store.busy { ProgressView("正在打开书库…") }
                else {
                    ContentUnavailableView {
                        Label("连接书库", systemImage: "books.vertical")
                    } description: {
                        Text(store.message ?? "设置服务地址后即可浏览书目")
                    } actions: {
                        Button("设置服务地址") { store.login = true }
                        if !store.address.isEmpty {
                            Button("重试") { Task { await store.connect() } }
                        }
                    }.background(.background)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if let issue = store.syncIssue {
                Text(issue).font(.caption).padding(8).background(.regularMaterial, in: Capsule())
            }
        }
        .sheet(isPresented: $model.login) { LoginView() }
        .fullScreenCover(item: $model.reading) { reading in
            if let client = store.client { ReaderView(reading: reading, api: client) }
        }
    }
}

struct SignInPrompt: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        ContentUnavailableView {
            Label("登录 EnjoyBook", systemImage: "person.crop.circle")
        } description: {
            Text("在不同设备间接着读，同步书架、书签与笔记。")
        } actions: {
            Button("登录或注册") { store.login = true }.buttonStyle(.borderedProminent)
        }
    }
}
