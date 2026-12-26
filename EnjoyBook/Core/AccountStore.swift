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
    var libraryQuery = ""
    private(set) var navigationSession = UUID()
    // Explicit shortcuts target a section's root. Ordinary tab switches preserve stacks.
    private(set) var libraryRoute = UUID()
    private(set) var shelfRoute = UUID()
    private(set) var profileRoute = UUID()
    var libraryCategory = "全部"

    func browse(_ category: String = "全部", search: String = "") {
        libraryCategory = category
        libraryQuery = search
        libraryRoute = UUID()
        select(1)
    }

    func showShelf() {
        shelfRoute = UUID()
        select(2)
    }

    func showProfile() {
        profileRoute = UUID()
        select(3)
    }

    func select(_ index: Int) {
        if index >= 2 && account == nil { login = true; return }
        guard index != tab else { return }
        tab = index
    }
    private(set) var client: APIClient?
    private(set) var account: Account?
    private(set) var state = ReaderState()
    @ObservationIgnored private var catalogTag: String?
    private(set) var catalog = Catalog(books: [], collections: nil)
    private(set) var busy = false
    private(set) var saving = false
    var login = false
    // Keep hidden tabs independent of every page-turn and timer tick.
    private var frozen: ReaderState?
    var browsing: ReaderState { frozen ?? state }
    var reading: Reading? {
        didSet { frozen = reading == nil ? nil : state }
    }
    var message: String?
    var syncIssue: String?
    private var timer: Task<Void, Never>?

    private static let dayKey: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM dd yyyy"
        formatter.timeZone = .autoupdatingCurrent
        return formatter
    }()

    var week: [Int] {
        let days = browsing.days
        let calendar = Calendar(identifier: .gregorian)
        let now = Date.now
        let offset = (calendar.component(.weekday, from: now) + 5) % 7
        let date = Self.dayKey
        return (0..<7).map { index in
            let day = calendar.date(byAdding: .day, value: index - offset, to: now) ?? now
            return days[date.string(from: day)] ?? 0
        }
    }

    var mostRecent: Book? {
        let entries = browsing.pos
        return entries.lazy.filter { self.catalog.byID[$0.key] != nil }
            .max { ($0.value.at ?? 0) < ($1.value.at ?? 0) }.flatMap { book($0.key) }
    }

    var recent: [Book] {
        let positions = browsing.pos
        return positions.keys.sorted { (positions[$0]?.at ?? 0) > (positions[$1]?.at ?? 0) }.compactMap { book($0) }
    }
    func book(_ id: String) -> Book? { catalog.byID[id] }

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
            let session = navigationSession
            let api = try APIClient(address)
            if let credentials {
                let action = credentials["inviteCode"] == nil ? "login" : "register"
                _ = try await api.data(action, method: "POST", body: JSONEncoder().encode(credentials))
            }
            let user: Account?
            do { user = try await api.fetch("state") }
            catch ServiceError.http(401) where credentials == nil { user = nil }
            let changed = user?.uid != account?.uid || api.origin != client?.origin
            let tag = changed || user?.role != account?.role ? nil : catalogTag
            let library = try await api.library(signedIn: user != nil, tag: tag)
            await pendingWrite?.value
            let pending: Pending?
            if let user, let url = Self.pendingURL(for: api, user: user) {
                pending = await Task.detached(priority: .userInitiated) {
                    guard let data = try? Data(contentsOf: url) else { return nil as Pending? }
                    return try? JSONDecoder().decode(Pending.self, from: data)
                }.value
            } else { pending = nil }
            guard navigationSession == session else { return }
            if changed {
                reading = nil
                resetNavigation()
            }
            client = api
            address = api.site.absoluteString
            if !usesBundledService { UserDefaults.standard.set(address, forKey: "server") }
            // A 304 keeps the decoded indexes and visible grids intact.
            if let (updated, validator) = library {
                catalog = updated
                catalogTag = validator
            }
            if changed || account?.rev != user?.rev || account?.role != user?.role || account?.name != user?.name {
                account = user
            }
            let remote = user?.state ?? ReaderState()
            if state != remote { state = remote }
            syncIssue = nil
            if let user, let pending, pending.base.uid == user.uid {
                if pending.current != user.state {
                    state = pending.current.merged(over: user.state, since: pending.base.state)
                }
                if state == user.state { persist() }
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

    private func resetNavigation() {
        navigationSession = UUID()
        libraryCategory = "全部"
        query = ""
        libraryQuery = ""
    }

    private func reset() {
        timer?.cancel()
        resetNavigation()
        tab = 0
        account = nil
        reading = nil
        state = ReaderState()
        catalogTag = nil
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

    private struct Pending: Codable, Sendable {
        let base: Account
        let current: ReaderState
    }
    // Keep only unsent reader state, isolated by service and user. Never persist chapters.
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?
    nonisolated private static func pendingURL(for client: APIClient, user account: Account) -> URL? {
        let key = Data(client.origin.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "\(key)-\(account.uid).json")
    }

    private func persist() {
        guard let account, let client else { return }
        let item = Pending(base: account, current: state)
        // Serialize atomic replacements. Superseded snapshots may be skipped before a write starts.
        let previous = pendingWrite
        previous?.cancel()
        pendingWrite = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            let saved = await Task.detached(priority: .utility) {
                guard let url = Self.pendingURL(for: client, user: account) else { return false }
                return Self.write(item, to: url)
            }.value
            if !saved, !Task.isCancelled { self?.syncIssue = "本机暂存失败，正在尝试同步" }
        }
    }

    nonisolated private static func write(_ item: Pending, to url: URL) -> Bool {
        if item.current == item.base.state { try? FileManager.default.removeItem(at: url); return true }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var file = url
            try JSONEncoder().encode(item)
                .write(to: url, options: [.atomic, .completeFileProtection])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try file.setResourceValues(flags)
            return true
        } catch { return false }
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
        await pendingWrite?.value
        do {
            for _ in 0..<3 {
                guard var base = account, base.state != state else { syncIssue = nil; return }
                var snapshot = base
                snapshot.state = state
                struct Revision: Decodable { let rev: Int }
                do {
                    let body = try await Task.detached(priority: .utility) { [snapshot] in
                        try JSONEncoder().encode(snapshot)
                    }.value
                    let result: Revision = try await client.fetch("state", method: "PUT", body: body)
                    guard account?.uid == base.uid else { return }
                    base.rev = result.rev
                    base.state = snapshot.state
                    account = base
                } catch ServiceError.http(409) {
                    let fresh: Account = try await client.fetch("state")
                    guard account?.uid == base.uid else { return }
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
