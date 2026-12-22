import Foundation
import Combine
import AuthenticationServices
import UIKit
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

@MainActor final class NativeSession: ObservableObject {
    static let shared = NativeSession()
    @Published var user: NativeUser?
    @Published var error: String?
    @Published var busy = false
    @Published var config: APIValue = .null
    private var appleState: String?
    private let names = NativeKeychain()
    func start() async {
        do {
            config = try await NativeServices.value("config")
            if try NativeConnection.shared.tokens() != nil { try await loadUser() }
        } catch { self.error = error.localizedDescription }
    }
    func loadUser() async throws { user = try await NativeConnection.shared.json(NativeUser.self, "auth/me") }
    func prepareApple(_ request: ASAuthorizationAppleIDRequest) {
        let state = UUID().uuidString
        appleState = state; request.state = state; request.requestedScopes = [.fullName, .email]
    }
    func apple(_ result: Result<ASAuthorization, Error>) async {
        busy = true; error = nil; defer { busy = false }
        do {
            let authorization = try result.get()
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let expected = appleState, credential.state == expected,
                  let bytes = credential.identityToken, let token = String(data: bytes, encoding: .utf8) else {
                throw ConnectionError.configuration("Apple did not return a valid identity token.")
            }
            appleState = nil
            let account = "apple-name." + credential.user
            if let fullName = credential.fullName {
                let name = PersonNameComponentsFormatter().string(from: fullName)
                if !name.isEmpty { try names.write(Data(name.utf8), account: account) }
            }
            var body = ["identityToken": token]
            if let cached = try names.read(account), let name = String(data: cached, encoding: .utf8) { body["displayName"] = name }
            try await exchange("apple", body: JSONEncoder().encode(body))
            try names.delete(account)
        } catch { self.error = error.localizedDescription }
    }
    func google() async {
        busy = true; error = nil; defer { busy = false }
        do {
            #if canImport(GoogleSignIn)
            guard !IntegrationConfig.googleID.isEmpty else { throw ConnectionError.configuration("Google client ID is missing.") }
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
                  var presenter = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { throw ConnectionError.configuration("No sign-in window is available.") }
            while let next = presenter.presentedViewController { presenter = next }
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: IntegrationConfig.googleID)
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let token = result.user.idToken?.tokenString else { throw ConnectionError.configuration("Google did not return an identity token.") }
            try await exchange("google", body: JSONEncoder().encode(["idToken": token]))
            #else
            throw ConnectionError.configuration("Resolve the GoogleSignIn Swift package in Xcode before signing in.")
            #endif
        } catch { self.error = error.localizedDescription }
    }
    private func exchange(_ provider: String, body: Data) async throws {
        let tokens = try await NativeConnection.shared.json(NativeTokens.self, "auth/\(provider)/token", method: "POST", body: body)
        try NativeConnection.shared.save(tokens)
        try await loadUser()
    }
    func logout() async {
        busy = true; error = nil; defer { busy = false }
        do {
            if let refresh = try NativeConnection.shared.tokens()?.refresh_token {
                _ = try await NativeServices.value("auth/logout", method: "POST", body: ["refresh_token": .string(refresh)])
            }
        } catch { self.error = "Signed out on this phone; server revocation failed: \(error.localizedDescription)" }
        do { try NativeConnection.shared.clear(); user = nil } catch { self.error = error.localizedDescription }
        #if canImport(GoogleSignIn)
        GIDSignIn.sharedInstance.signOut()
        #endif
    }
    static func open(_ url: URL) -> Bool {
        #if canImport(GoogleSignIn)
        return GIDSignIn.sharedInstance.handle(url)
        #else
        return false
        #endif
    }
}
