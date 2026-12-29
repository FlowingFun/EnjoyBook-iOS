
@main struct TurnApp: App {
    @State private var store = AccountStore()
    var body: some Scene {
        WindowGroup {
            Group {
                if let reading = store.reading, let client = store.client {
                    ReaderView(reading: reading, api: client).environment(store)
                } else {
                    ProgressView().task {
                        store.setupMotion()
                        store.open(store.catalog.books[0])
                    }
                }
            }.preferredColorScheme(.light)
        }
    }
}
