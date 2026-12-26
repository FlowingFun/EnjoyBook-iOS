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

    func data(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let url = URL(string: path, relativeTo: api)?.absoluteURL,
              url.absoluteString.hasPrefix(api.absoluteString), !url.pathComponents.contains("..")
        else { throw ServiceError.invalidServer }
        var request = URLRequest(url: url)
        request.mainDocumentURL = site
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue(origin, forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw ServiceError.http(code) }
        return data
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
