import Foundation
import Security
import CryptoKit
import DeviceCheck

nonisolated enum ConnectionError: LocalizedError {
    case configuration(String), http(Int, String), invalidResponse, interruptedStream
    var errorDescription: String? {
        switch self {
        case .configuration(let text): return text
        case .http(let code, let text): return text.isEmpty ? "Request failed (HTTP \(code))." : text
        case .invalidResponse: return "The server returned an unreadable response."
        case .interruptedStream: return "The response was interrupted. Please retry."
        }
    }
    var status: Int? { if case .http(let code, _) = self { return code }; return nil }
}

nonisolated enum IntegrationConfig {
    static var baseURL: URL {
        let fallback = URL(string: "https://example.invalid/api/")!
        guard let configured = Bundle.main.object(forInfoDictionaryKey: "KitabimAPIBaseURL") as? String,
              let url = URL(string: configured),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return fallback
        }
        if scheme == "https" { return url }
        if scheme == "http", ["localhost", "127.0.0.1", "::1"].contains(host) { return url }
        return fallback
    }
    static var isLocal: Bool {
        let host = baseURL.host?.lowercased() ?? ""
        return ["localhost", "127.0.0.1", "::1"].contains(host)
    }
    static var googleID: String { Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? "" }
}

nonisolated final class NativeKeychain: @unchecked Sendable {
    private let service: String
    init(service: String = (Bundle.main.bundleIdentifier ?? "KitabimAI") + ".native") { self.service = service }
    func read(_ account: String) throws -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var output: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &output)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw ConnectionError.configuration("Keychain read failed (\(status)).") }
        return output as? Data
    }
    func write(_ data: Data, account: String, accessible: CFString = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        let values: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: accessible]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ConnectionError.configuration("Keychain save failed (\(status)).") }
    }
    func delete(_ account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ConnectionError.configuration("Keychain delete failed (\(status)).")
        }
    }
}

@MainActor final class NativeAttestation {
    private let base: URL
    private let keychain: NativeKeychain
    private var token: String?
    private var expires = Date.distantPast
    private var flight: Task<String, Error>?
    private var account: String { "attest." + base.absoluteString }
    init(base: URL, keychain: NativeKeychain) { self.base = base; self.keychain = keychain }
    func invalidate() { token = nil; expires = .distantPast }
    func headers() async throws -> [String: String] {
        #if targetEnvironment(simulator)
        throw ConnectionError.configuration("App Attest requires a physical iPhone. Run this app on your registered development device.")
        #else
        guard DCAppAttestService.shared.isSupported else {
            throw ConnectionError.configuration("App Attest is unavailable on this device.")
        }
        if let token, expires.timeIntervalSinceNow > 120 { return ["X-Kitabim-Client-Token": token] }
        if let flight { return ["X-Kitabim-Client-Token": try await flight.value] }
        let task = Task { try await self.renew() }
        flight = task
        defer { flight = nil }
        return ["X-Kitabim-Client-Token": try await task.value]
        #endif
    }
    private struct Challenge: Decodable { let challenge: String; let expiresIn: Int }
    private struct Token: Decodable { let clientToken: String; let expiresIn: Int }
    private func challenge() async throws -> String {
        var request = URLRequest(url: base.appendingPathComponent("attest/challenge"))
        request.timeoutInterval = 25
        let (bytes, response) = try await NativeHTTP.session.data(for: request)
        try NativeConnection.check(response, bytes)
        return try JSONDecoder().decode(Challenge.self, from: bytes).challenge
    }
    private func post(_ path: String, _ body: [String: String]) async throws -> String {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "POST"; request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await NativeHTTP.session.data(for: request)
        try NativeConnection.check(response, data)
        let responseToken = try JSONDecoder().decode(Token.self, from: data)
        token = responseToken.clientToken
        expires = Date().addingTimeInterval(Double(responseToken.expiresIn))
        return responseToken.clientToken
    }
    private func renew() async throws -> String {
        let service = DCAppAttestService.shared
        if let data = try keychain.read(account), let key = String(data: data, encoding: .utf8) {
            do {
                let nonce = try await challenge()
                // One compact JSON field, no whitespace. Hash exactly the bytes sent.
                let clientData = try JSONSerialization.data(withJSONObject: ["challenge": nonce], options: [.sortedKeys, .withoutEscapingSlashes])
                let assertion = try await service.generateAssertion(key, clientDataHash: Data(SHA256.hash(data: clientData)))
                return try await post("attest/ios/assert", ["keyId": key, "challenge": nonce,
                    "assertion": assertion.base64EncodedString(), "clientData": clientData.base64EncodedString()])
            } catch {
                let ns = error as NSError
                let invalidKey = ns.domain == DCError.errorDomain && ns.code == DCError.invalidKey.rawValue
                let missingKey = (error as? ConnectionError)?.status == 404 || (error as? ConnectionError)?.status == 410
                guard invalidKey || missingKey else { throw error } // Never discard valid keys on a timeout/server outage.
                try keychain.delete(account)
            }
        }
        let key = try await service.generateKey()
        let nonce = try await challenge()
        let object = try await service.attestKey(key, clientDataHash: Data(SHA256.hash(data: Data(nonce.utf8))))
        let result = try await post("attest/ios/register", ["keyId": key, "challenge": nonce, "attestationObject": object.base64EncodedString()])
        try keychain.write(Data(key.utf8), account: account)
        return result
    }
}

nonisolated struct NativeTokens: Codable, Sendable {
    let access_token: String
    var refresh_token: String?
}

@MainActor final class NativeConnection {
    static let shared = NativeConnection()
    nonisolated static let sessionDidInvalidate = Notification.Name("KitabimAI.NativeConnection.sessionDidInvalidate")
    let baseURL: URL
    private let keychain = NativeKeychain()
    private let attest: NativeAttestation
    private var refreshFlight: Task<Void, Error>?
    private var sessionRevision = UUID()
    private var tokenAccount: String { "session." + baseURL.absoluteString }
    init(baseURL: URL = IntegrationConfig.baseURL) {
        self.baseURL = baseURL
        self.attest = NativeAttestation(base: baseURL, keychain: NativeKeychain())
    }
    func tokens() throws -> NativeTokens? {
        guard let data = try keychain.read(tokenAccount) else { return nil }
        return try JSONDecoder().decode(NativeTokens.self, from: data)
    }
    func save(_ tokens: NativeTokens) throws {
        try keychain.write(JSONEncoder().encode(tokens), account: tokenAccount, accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        sessionRevision = UUID()
    }
    func clear() throws {
        sessionRevision = UUID()
        refreshFlight?.cancel(); refreshFlight = nil
        try keychain.delete(tokenAccount)
    }
    nonisolated static func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ConnectionError.invalidResponse }
        guard !(200..<300).contains(http.statusCode) else { return }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let rawDetail = object?["detail"] as? String ?? object?["message"] as? String ?? "Request failed (HTTP \(http.statusCode))."
        let detail = String(rawDetail.prefix(500))
        throw ConnectionError.http(http.statusCode, detail)
    }
    func request(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) async throws -> URLRequest {
        guard !path.contains(".."), !path.contains("://"), !path.contains("%"), !path.contains("\\"), !path.hasPrefix("/") else { throw ConnectionError.invalidResponse }
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw ConnectionError.invalidResponse
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw ConnectionError.invalidResponse }
        var req = URLRequest(url: url); req.httpMethod = method; req.httpBody = body
        req.timeoutInterval = 30; req.httpShouldHandleCookies = false
        req.setValue(KitabimLanguage.requestLanguage, forHTTPHeaderField: "Accept-Language")
        req.setValue(UUID().uuidString, forHTTPHeaderField: "X-Request-ID")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        for (key, value) in try await attest.headers() { req.setValue(value, forHTTPHeaderField: key) }
        if let access = try tokens()?.access_token { req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization") }
        return req
    }
    func send(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        var req = try await request(path, method: method, query: query, body: body)
        var (data, response) = try await NativeHTTP.session.data(for: req)
        if Self.clientRejected(response, data) {
            attest.invalidate()
            req = try await request(path, method: method, query: query, body: body)
            (data, response) = try await NativeHTTP.session.data(for: req)
        }
        if !Self.clientRejected(response, data), (response as? HTTPURLResponse)?.statusCode == 401, try tokens()?.refresh_token != nil {
            try await refresh()
            req = try await request(path, method: method, query: query, body: body)
            (data, response) = try await NativeHTTP.session.data(for: req)
        }
        try Self.check(response, data)
        return data
    }
    func json<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        let data = try await send(path, method: method, query: query, body: body)
        return try JSONDecoder().decode(type, from: data)
    }
    func refresh() async throws {
        if let refreshFlight { return try await refreshFlight.value }
        let revision = sessionRevision
        let task = Task {
            guard let saved = try self.tokens(), let refresh = saved.refresh_token else { throw ConnectionError.http(401, "Please sign in.") }
            var req = URLRequest(url: self.baseURL.appendingPathComponent("auth/refresh"))
            req.httpMethod = "POST"; req.timeoutInterval = 30; req.httpShouldHandleCookies = false
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            for (key, value) in try await self.attest.headers() { req.setValue(value, forHTTPHeaderField: key) }
            req.httpBody = try JSONEncoder().encode(["refresh_token": refresh])
            var (data, response) = try await NativeHTTP.session.data(for: req)
            if Self.clientRejected(response, data) {
                self.attest.invalidate()
                for (key, value) in try await self.attest.headers() { req.setValue(value, forHTTPHeaderField: key) }
                (data, response) = try await NativeHTTP.session.data(for: req)
            }
            if !Self.clientRejected(response, data), (response as? HTTPURLResponse)?.statusCode == 401, revision == self.sessionRevision {
                try self.clear()
                NotificationCenter.default.post(name: Self.sessionDidInvalidate, object: nil)
            }
            try Self.check(response, data)
            var updated = try JSONDecoder().decode(NativeTokens.self, from: data)
            updated.refresh_token = updated.refresh_token ?? refresh
            try Task.checkCancellation()
            guard revision == self.sessionRevision else { throw CancellationError() }
            try self.keychain.write(JSONEncoder().encode(updated), account: self.tokenAccount, accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        }
        refreshFlight = task
        defer { refreshFlight = nil }
        try await task.value
    }
    // SSE/TTS retry only before consuming any response bytes, so no generated content is duplicated.
    func stream(_ path: String, body: Data, accept: String) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        var refreshedUser = false, refreshedClient = false
        for _ in 0..<3 {
            var req = try await request(path, method: "POST", body: body)
            req.timeoutInterval = 180; req.setValue(accept, forHTTPHeaderField: "Accept")
            let (bytes, response) = try await NativeHTTP.session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else { throw ConnectionError.invalidResponse }
            if http.statusCode == 200 { return (bytes, http) }
            var data = Data()
            for try await byte in bytes { data.append(byte); if data.count >= 8192 { break } }
            if Self.clientRejected(response, data), !refreshedClient {
                refreshedClient = true; attest.invalidate(); continue
            }
            if !Self.clientRejected(response, data), http.statusCode == 401, !refreshedUser, try tokens()?.refresh_token != nil {
                refreshedUser = true; try await refresh(); continue
            }
            try Self.check(response, data)
        }
        throw ConnectionError.http(401, "Please sign in again.")
    }
    nonisolated private static func clientRejected(_ response: URLResponse, _ data: Data) -> Bool {
        guard let http = response as? HTTPURLResponse, [401, 403].contains(http.statusCode),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let detail = object["detail"] as? String else { return false }
        let text = detail.lowercased()
        return text.contains("client token") || text.contains("attestation") || text.contains("client-token")
    }
}

// Redirects to object storage must not inherit native app or user credentials.
nonisolated final class NativeHTTP: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let session = URLSession(configuration: .default, delegate: NativeHTTP(), delegateQueue: nil)
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var next = request
        let oldScheme = response.url?.scheme?.lowercased()
        let newScheme = request.url?.scheme?.lowercased()
        let oldHost = response.url?.host?.lowercased()
        let newHost = request.url?.host?.lowercased()
        if newHost != oldHost || newScheme != oldScheme || request.url?.port != response.url?.port {
            for header in ["Authorization", "X-Kitabim-Client-Token", "Cookie"] { next.setValue(nil, forHTTPHeaderField: header) }
        }
        if oldScheme == "https" && newScheme != "https" { completionHandler(nil) }
        else { completionHandler(next) }
    }
}
