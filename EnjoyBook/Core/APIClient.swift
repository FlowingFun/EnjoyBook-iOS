import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum ServiceError: LocalizedError {
    case invalidServer, http(Int), corrupt
    var errorDescription: String? {
        switch self {
        case .invalidServer: "请输入 HTTPS 服务地址"
        case .http(401): "登录已失效，或账号密码有误"
        case .http(403): "没有访问权限，请检查服务地址或账号"
        case .http(404): "内容暂不可用，请检查服务地址"
        case .http(409): "用户名已使用，或其他设备正在同步"
        case .http(400): "请检查用户名、密码、邀请码或同步内容"
        case .http(429): "访问过于频繁，请稍后再试"
        case .http(let code): "服务暂不可用（\(code)）"
        case .corrupt: "服务返回的内容无法读取"
        }
    }
}

private final class RejectRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct APIClient: Sendable {
    let site, api: URL
    let origin: String
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 65
        return URLSession(configuration: config, delegate: RejectRedirect(), delegateQueue: nil)
    }()

    init(_ address: String) throws {
        guard var parts = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", !(parts.host ?? "").isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw ServiceError.invalidServer }
        let path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard ["", "enjoy-book", "enjoy-reading"].contains(path) else { throw ServiceError.invalidServer }
        parts.path = ""
        guard let root = parts.url else { throw ServiceError.invalidServer }
        origin = root.absoluteString
        site = root.appending(path: "enjoy-book")
        // The server scopes its Secure, HttpOnly cookie to this original path.
        api = root.appending(path: "enjoy-reading/api/")
    }

    private func send(_ path: String, method: String, body: Data?, tag: String? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: path, relativeTo: api)?.absoluteURL,
              url.absoluteString.hasPrefix(api.absoluteString), !url.pathComponents.contains("..")
        else { throw ServiceError.invalidServer }
        var request = URLRequest(url: url)
        request.mainDocumentURL = site
        request.httpMethod = method
        if let tag { request.setValue(tag, forHTTPHeaderField: "If-None-Match") }
        if let body {
            request.httpBody = body
            request.setValue(origin, forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ServiceError.corrupt }
        guard (200...299).contains(http.statusCode) || (tag != nil && http.statusCode == 304)
        else { throw ServiceError.http(http.statusCode) }
        return (data, http)
    }

    func data(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        try await send(path, method: method, body: body).0
    }

    func library(signedIn: Bool, tag: String?) async throws -> (Catalog, String?)? {
        let (bytes, http) = try await send(signedIn ? "library" : "catalog", method: "GET", body: nil, tag: tag)
        if http.statusCode == 304 { return nil }
        return (try JSONDecoder().decode(Catalog.self, from: bytes), http.value(forHTTPHeaderField: "ETag"))
    }

    func fetch<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        let bytes = try await data(path, method: method, body: body)
        return try JSONDecoder().decode(T.self, from: bytes)
    }

    func forgetSession() {
        let jar = HTTPCookieStorage.shared
        for cookie in jar.cookies(for: api) ?? [] where cookie.path == api.path + (api.path.hasSuffix("/") ? "" : "/") {
            jar.deleteCookie(cookie)
        }
    }
}

// Bounded fan-out prevents an illustrated chapter from occupying every connection.
// Preserve source order even if a later illustration finishes first.
func loadIllustrations<T: Sendable>(_ images: [Illustration],
                                    load: @escaping @Sendable (Illustration) async throws -> T) async throws -> [Int: T] {
    try await withThrowingTaskGroup(of: (Int, T).self) { group in
        var next = 0
        var results = [Int: T]()
        while next < images.count {
            try Task.checkCancellation()
            let index = next
            group.addTask { (index, try await load(images[index])) }
            next += 1
            if next >= 3, let (key, value) = try await group.next() { results[key] = value }
        }
        for try await (key, value) in group { results[key] = value }
        var lines = [Int: T]()
        for (index, image) in images.enumerated() { lines[image.line] = results[index] }
        return lines
    }
}
