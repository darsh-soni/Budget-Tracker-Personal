import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct AuthSession: Codable, Hashable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var userId: String
    public var email: String
}

public protocol SessionStorage: AnyObject, Sendable {
    func load() -> AuthSession?
    func save(_ session: AuthSession?)
}

public final class MemorySessionStorage: SessionStorage, @unchecked Sendable {
    private var value: AuthSession?
    public init(_ value: AuthSession? = nil) { self.value = value }
    public func load() -> AuthSession? { value }
    public func save(_ session: AuthSession?) { value = session }
}

public struct SupabaseError: LocalizedError, Sendable {
    public var status: Int
    public var message: String
    public var errorDescription: String? { message }
    public var isAuth: Bool { status == 401 || status == 403 }
}

/// Small Supabase client over URLSession: GoTrue password auth + PostgREST + Edge Functions.
public final class SupabaseClient: @unchecked Sendable {
    public let baseURL: URL
    public let apiKey: String
    private let storage: SessionStorage
    private let lock = NSLock()
    private var _session: AuthSession?
    private let urlSession: URLSession
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            guard let date = PGDate.parse(s) else { throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)")) }
            return date
        }
        return d
    }()

    public init(url: URL = LedgerConfig.supabaseURL, key: String = LedgerConfig.supabaseKey, storage: SessionStorage, urlSession: URLSession = .shared) {
        self.baseURL = url; self.apiKey = key; self.storage = storage; self.urlSession = urlSession
        self._session = storage.load()
    }

    public var session: AuthSession? { lock.lock(); defer { lock.unlock() }; return _session }
    private func setSession(_ s: AuthSession?) { lock.lock(); _session = s; lock.unlock(); storage.save(s) }

    // MARK: HTTP

    private func perform(_ request: URLRequest) async throws -> (Data, Int) {
        try await withCheckedThrowingContinuation { cont in
            urlSession.dataTask(with: request) { data, response, error in
                if let error { cont.resume(throwing: error); return }
                cont.resume(returning: (data ?? Data(), (response as? HTTPURLResponse)?.statusCode ?? 0))
            }.resume()
        }
    }

    static func errorMessage(_ data: Data, status: Int) -> String {
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for k in ["message", "msg", "error_description", "error"] { if let s = obj[k] as? String, !s.isEmpty { return s } }
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.isEmpty ? "Request failed (\(status))" : String(text.prefix(200))
    }

    private func request(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Encodable? = nil,
                         headers: [String: String] = [:], authorized: Bool = true) async throws -> Data {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if authorized { req.setValue("Bearer \(try await validAccessToken())", forHTTPHeaderField: "Authorization") }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body { req.httpBody = try JSONEncoder().encode(AnyEncodable(body)) }
        let (data, status) = try await perform(req)
        guard (200..<300).contains(status) else { throw SupabaseError(status: status, message: Self.errorMessage(data, status: status)) }
        return data
    }

    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T { try decoder.decode(type, from: data) }

    // MARK: Auth

    private struct TokenResponse: Decodable {
        let access_token: String?
        let refresh_token: String?
        let expires_in: Double?
        let user: UserInfo?
        struct UserInfo: Decodable { let id: String; let email: String? }
    }

    private func session(from data: Data) throws -> AuthSession? {
        let r = try decoder.decode(TokenResponse.self, from: data)
        guard let access = r.access_token, let refresh = r.refresh_token, let user = r.user else { return nil }
        return AuthSession(accessToken: access, refreshToken: refresh, expiresAt: Date().addingTimeInterval(r.expires_in ?? 3600),
                           userId: user.id, email: user.email ?? "")
    }

    @discardableResult
    public func signIn(email: String, password: String) async throws -> AuthSession {
        let data = try await request("POST", "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "password")],
                                     body: ["email": email, "password": password], authorized: false)
        guard let s = try session(from: data) else { throw SupabaseError(status: 500, message: "Sign-in returned no session.") }
        setSession(s)
        return s
    }

    /// Returns true when the account is ready (signed in), false when an email confirmation is needed first.
    public func signUp(email: String, password: String) async throws -> Bool {
        let data = try await request("POST", "auth/v1/signup", body: ["email": email, "password": password], authorized: false)
        if let s = try session(from: data) { setSession(s); return true }
        return false
    }

    public func resetPassword(email: String) async throws {
        _ = try await request("POST", "auth/v1/recover", body: ["email": email], authorized: false)
    }

    public func signOut() { setSession(nil) }

    private func refresh(_ s: AuthSession) async throws -> AuthSession {
        let data = try await request("POST", "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                                     body: ["refresh_token": s.refreshToken], authorized: false)
        guard let n = try session(from: data) else { throw SupabaseError(status: 401, message: "Session expired. Sign in again.") }
        setSession(n)
        return n
    }

    public func validAccessToken() async throws -> String {
        guard let s = session else { throw SupabaseError(status: 401, message: "Not signed in.") }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s.accessToken }
        do { return try await refresh(s).accessToken }
        catch let e as SupabaseError where e.status >= 400 && e.status < 500 { setSession(nil); throw e }
    }

    // MARK: PostgREST

    public func select<T: Decodable>(_ table: String, _ query: [URLQueryItem]) async throws -> [T] {
        try decoder.decode([T].self, from: try await request("GET", "rest/v1/\(table)", query: query))
    }

    public func selectOne<T: Decodable>(_ table: String, _ query: [URLQueryItem]) async throws -> T {
        let data = try await request("GET", "rest/v1/\(table)", query: query, headers: ["Accept": "application/vnd.pgrst.object+json"])
        return try decoder.decode(T.self, from: data)
    }

    @discardableResult
    public func insert<T: Decodable>(_ table: String, _ rows: [[String: JSON]], returning: T.Type) async throws -> [T] {
        let data = try await request("POST", "rest/v1/\(table)", body: rows, headers: ["Prefer": "return=representation"])
        return try decoder.decode([T].self, from: data)
    }

    public func insert(_ table: String, _ rows: [[String: JSON]]) async throws {
        _ = try await request("POST", "rest/v1/\(table)", body: rows, headers: ["Prefer": "return=minimal"])
    }

    @discardableResult
    public func upsert<T: Decodable>(_ table: String, _ rows: [[String: JSON]], onConflict: String, returning: T.Type) async throws -> [T] {
        let data = try await request("POST", "rest/v1/\(table)", query: [URLQueryItem(name: "on_conflict", value: onConflict)], body: rows,
                                     headers: ["Prefer": "resolution=merge-duplicates,return=representation"])
        return try decoder.decode([T].self, from: data)
    }

    /// PATCH rows matching `filter` (e.g. [eq("id", x)]). Returns the number of rows changed.
    @discardableResult
    public func update(_ table: String, filter: [URLQueryItem], set: [String: JSON]) async throws -> Int {
        let data = try await request("PATCH", "rest/v1/\(table)", query: filter + [URLQueryItem(name: "select", value: "id")], body: set,
                                     headers: ["Prefer": "return=representation"])
        return ((try? JSONSerialization.jsonObject(with: data)) as? [Any])?.count ?? 0
    }

    public func delete(_ table: String, filter: [URLQueryItem]) async throws {
        _ = try await request("DELETE", "rest/v1/\(table)", query: filter)
    }

    public func rpc<T: Decodable>(_ function: String, _ params: [String: JSON] = [:], returning: T.Type) async throws -> T {
        try decoder.decode(T.self, from: try await request("POST", "rest/v1/rpc/\(function)", body: params))
    }

    // MARK: Wallet endpoint (test)

    public struct WalletTest: Decodable, Sendable {
        public struct Parsed: Decodable, Sendable { public let amount_cents: Int?; public let merchant: String?; public let card: String?; public let card_matched: Bool? }
        public let ok: Bool?
        public let parsed: Parsed?
        public let error: String?
    }

    /// Sends a dry-run transaction exactly like the iOS Shortcut does (nothing is saved).
    public func testWalletEndpoint(apiKey: String, cardName: String) async throws -> WalletTest {
        var req = URLRequest(url: LedgerConfig.walletEndpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["amount": "$4.25", "merchant": "Test Coffee Shop", "card": cardName, "test": true])
        let (data, status) = try await perform(req)
        guard (200..<300).contains(status) else { throw SupabaseError(status: status, message: Self.errorMessage(data, status: status)) }
        return try decoder.decode(WalletTest.self, from: data)
    }
}

// MARK: - Query helpers

public func eq(_ column: String, _ value: String) -> URLQueryItem { URLQueryItem(name: column, value: "eq.\(value)") }
public func neq(_ column: String, _ value: String) -> URLQueryItem { URLQueryItem(name: column, value: "neq.\(value)") }
public func gte(_ column: String, _ value: String) -> URLQueryItem { URLQueryItem(name: column, value: "gte.\(value)") }
public func lt(_ column: String, _ value: String) -> URLQueryItem { URLQueryItem(name: column, value: "lt.\(value)") }
public func isNull(_ column: String) -> URLQueryItem { URLQueryItem(name: column, value: "is.null") }
public func notNull(_ column: String) -> URLQueryItem { URLQueryItem(name: column, value: "not.is.null") }
public func ilike(_ column: String, _ pattern: String) -> URLQueryItem { URLQueryItem(name: column, value: "ilike.\(pattern)") }
public func sel(_ columns: String = "*") -> URLQueryItem { URLQueryItem(name: "select", value: columns) }
public func order(_ spec: String) -> URLQueryItem { URLQueryItem(name: "order", value: spec) }
public func limit(_ n: Int) -> URLQueryItem { URLQueryItem(name: "limit", value: String(n)) }
public func offset(_ n: Int) -> URLQueryItem { URLQueryItem(name: "offset", value: String(n)) }
/// Escape % _ and \ for an ilike pattern; PostgREST uses * as the wildcard in URLs.
public func likeEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
        .replacingOccurrences(of: "*", with: "")
}

struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ value: Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}
