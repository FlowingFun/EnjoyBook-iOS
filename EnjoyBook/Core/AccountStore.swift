import Foundation
import Observation

struct Reading: Identifiable {
    let id = UUID()
    let book: Book
    let mark: Mark?
}

@MainActor @Observable
final class AccountStore {
    static let bundledAddress = (Bundle.main.object(forInfoDictionaryKey: "EnjoyBookAPIBaseURL") as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    var usesBundledService: Bool { !Self.bundledAddress.isEmpty }
    var address = AccountStore.bundledAddress.isEmpty
        ? UserDefaults.standard.string(forKey: "server") ?? "" : AccountStore.bundledAddress
    var tab = 0
    var query = ""
    var shelfRecent = false

    func select(_ index: Int) {
        if index >= 2 && account == nil { login = true; return }
        query = ""
        tab = index
    }
    private(set) var client: APIClient?
    private(set) var account: Account?
    private(set) var state = ReaderState()
    private(set) var catalog = Catalog(books: [], collections: nil)
    private(set) var busy = false
    private(set) var saving = false
    var login = false
    var reading: Reading?
    var message: String?
    var syncIssue: String?
    private var timer: Task<Void, Never>?

    var week: [Int] {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date.now
        let offset = (calendar.component(.weekday, from: now) + 5) % 7
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "EEE MMM dd yyyy"
        return (0..<7).map { index in
            let day = calendar.date(byAdding: .day, value: index - offset, to: now) ?? now
            return state.days[date.string(from: day)] ?? 0
        }
    }

    var recent: [Book] {
        catalog.books.filter { state.pos[$0.i] != nil }.sorted {
            (state.pos[$0.i]?.at ?? 0) > (state.pos[$1.i]?.at ?? 0)
        }
    }
    func book(_ id: String) -> Book? { catalog.books.first { $0.i == id } }

    func open(_ book: Book, at mark: Mark? = nil) {
        guard account != nil else { login = true; return }
        reading = Reading(book: book, mark: mark ?? state.pos[book.i])
    }

    func connect(credentials: [String: String]? = nil) async {
        guard !busy, !saving else { return }
        if address.isEmpty { login = true; return }
        busy = true
        defer { busy = false }
        do {
            let api = try APIClient(address)
            if let credentials {
                let action = credentials["inviteCode"] == nil ? "login" : "register"
                _ = try await api.data(action, method: "POST", body: JSONEncoder().encode(credentials))
            }
            let user: Account?
            do { user = try await api.fetch("state") }
            catch ServiceError.http(401) where credentials == nil { user = nil }
            let library: Catalog = try await api.fetch(user == nil ? "catalog" : "library")
            let changed = user?.uid != account?.uid || api.origin != client?.origin
            if changed { reading = nil }
            client = api
            address = api.site.absoluteString
            if !usesBundledService { UserDefaults.standard.set(address, forKey: "server") }
            catalog = library
            account = user
            state = user?.state ?? ReaderState()
            syncIssue = nil
            if let user, let url = pendingURL,
               let data = try? Data(contentsOf: url),
               let pending = try? JSONDecoder().decode(Pending.self, from: data),
               pending.base.uid == user.uid {
                if pending.current != user.state {
                    state = pending.current.merged(over: user.state, since: pending.base.state)
                }
                if state == user.state { try? FileManager.default.removeItem(at: url) }
                else { schedule() }
            }
            login = false
            message = nil
        } catch { message = error.localizedDescription }
    }

    func logout() async {
        guard !busy, !saving, let client else { return }
        await flush()
        guard syncIssue == nil, !saving, account != nil, account?.state == state else { return }
        busy = true
        do { _ = try await client.data("logout", method: "POST", body: Data("{}".utf8)) }
        catch { message = "已清除本机会话。服务端未确认退出。" }
        client.forgetSession()
        reset()
        busy = false
        await connect()
    }

    func sessionExpired() {
        reset()
        login = true
    }

    private func reset() {
        timer?.cancel()
        tab = 0
        account = nil
        reading = nil
        state = ReaderState()
        catalog = Catalog(books: [], collections: nil)
        syncIssue = nil
    }

    func toggle(_ book: Book) {
        guard account != nil else { login = true; return }
        change {
            if $0.shelf.contains(book.i) { $0.shelf.removeAll { $0 == book.i } }
            else { $0.shelf.insert(book.i, at: 0) }
        }
    }

    private struct Pending: Codable {
        let base: Account
        let current: ReaderState
    }
    // Keep only unsent reader state, isolated by service and user. Never persist chapters.
    private var pendingURL: URL? {
        guard let client, let account else { return nil }
        let key = Data(client.origin.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "\(key)-\(account.uid).json")
    }

    private func persist() {
        guard let account, let url = pendingURL else { return }
        if state == account.state { try? FileManager.default.removeItem(at: url); return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var file = url
            try JSONEncoder().encode(Pending(base: account, current: state))
                .write(to: url, options: [.atomic, .completeFileProtection])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try file.setResourceValues(flags)
        } catch { syncIssue = "本机暂存失败，正在尝试同步" }
    }

    func change(_ update: (inout ReaderState) -> Void) {
        guard account != nil else { return }
        update(&state)
        persist()
        schedule()
    }

    private func schedule() {
        guard timer == nil else { return }
        timer = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            timer = nil
            await flush()
        }
    }

    func flush() async {
        guard !saving, !busy, let client else { return }
        saving = true
        defer { saving = false }
        do {
            for _ in 0..<3 {
                guard var base = account, base.state != state else { syncIssue = nil; return }
                var snapshot = base
                snapshot.state = state
                struct Revision: Decodable { let rev: Int }
                do {
                    let result: Revision = try await client.fetch("state", method: "PUT", body: JSONEncoder().encode(snapshot))
                    base.rev = result.rev
                    base.state = snapshot.state
                    account = base
                } catch ServiceError.http(409) {
                    let fresh: Account = try await client.fetch("state")
                    guard fresh.uid == base.uid else { throw ServiceError.http(401) }
                    state = state.merged(over: fresh.state, since: base.state)
                    account = fresh
                }
                persist()
                if account?.state == state { syncIssue = nil; return }
            }
            schedule()
        } catch ServiceError.http(401) {
            sessionExpired()
        } catch {
            syncIssue = "尚未同步 · " + error.localizedDescription
        }
    }
}
