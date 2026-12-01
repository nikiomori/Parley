#if os(macOS)
import AppKit
#else
import AuthenticationServices
#endif
import CryptoKit
import Network

/// Sign in with ChatGPT: translations run on the user's ChatGPT Plus or Pro plan through OpenAI's
/// official flow for open-source, locally run apps (developers.openai.com/siwc). No client secret,
/// no partner key: a public client registered on first sign-in, PKCE, and a loopback redirect.
enum ChatGPTAccount {
    static let issuer = "https://auth.openai.com"
    static let authorizeURL = URL(string: "https://auth.openai.com/api/accounts/authorize")!
    static let tokenURL = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
    static let revokeURL = URL(string: "https://auth.openai.com/api/accounts/oauth/revoke")!
    static let resource = "https://api.openai.com/v1"
    static let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    static let planScope = "chatgpt.tokens.use.direct"
    static let usageURL = URL(string: "https://chatgpt.com/settings/usage")!
    static let callbackPath = "/auth/callback"

    struct Session: Codable {
        var clientID: String
        var accessToken: String
        var refreshToken: String
        var idToken: String
        var expiresAt: Date
        var scopes: [String]
        var email: String?

        var canUsePlan: Bool { scopes.contains(ChatGPTAccount.planScope) }
    }

    // MARK: Stored state

    /// One stable id per Mac, sent as ext_agent_host_id. An identifier, not a credential.
    static var hostID: String {
        let key = "chatgptHostID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = "urn:uuid:\(UUID().uuidString.lowercased())"
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    /// The client id OpenAI issued on first sign-in; reused so later sign-ins reach the same grant.
    static var issuedClientID: String? {
        get { UserDefaults.standard.string(forKey: "chatgptClientID") }
        set { UserDefaults.standard.set(newValue, forKey: "chatgptClientID") }
    }

    static var session: Session? {
        get { Keychain.readData(account: "chatgpt-session").flatMap { try? JSONDecoder().decode(Session.self, from: $0) } }
        set { Keychain.saveData(newValue.flatMap { try? JSONEncoder().encode($0) }, account: "chatgpt-session") }
    }

    // MARK: Sign in

    /// Opens the browser to OpenAI, waits for the loopback callback, and stores the session.
    static func signIn() async throws -> Session {
        let verifier = randomToken(32)
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = randomToken(24), nonce = randomToken(24)
        let server = try await LoopbackServer.start()
        defer { server.stop() }
        let redirect = "http://127.0.0.1:\(server.port)\(callbackPath)"

        var items = [
            URLQueryItem(name: "client_id", value: issuedClientID ?? "dynamic_agent_client"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "resource", value: resource),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "ext_agent_host_id", value: hostID),
        ]
        if issuedClientID == nil {
            items.append(URLQueryItem(name: "agent_name_hint", value: "Parley"))
        } else if let previous = session {
            items.append(URLQueryItem(name: "id_token_hint", value: previous.idToken))
            if let email = previous.email { items.append(URLQueryItem(name: "login_hint", value: email)) }
        }
        var components = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = items
        #if os(macOS)
        NSWorkspace.shared.open(components.url!)
        #else
        // Safari would put Parley in the background, where it can't hear the redirect: the browser opens as a sheet
        // over Parley instead. The scheme is never used; closing the sheet ends the wait.
        let anchor = SignInAnchor()
        let browser = ASWebAuthenticationSession(url: components.url!, callback: .customScheme("parley")) { _, _ in
            Task { @MainActor in server.stop() }
        }
        browser.presentationContextProvider = anchor
        guard browser.start() else { throw EngineError.plan("Couldn't open the sign-in page. Try again.") }
        defer { browser.cancel() }
        #endif

        let callback = try await server.waitForCallback()
        if let error = callback["error"] {
            throw EngineError.plan(error == "access_denied" ? "Sign-in was cancelled." : "Sign-in failed: \(error).")
        }
        guard callback["state"] == state, let code = callback["code"] else { throw EngineError.plan("Sign-in failed: the reply didn't match. Try again.") }
        // A first registration returns the issued client id; a reauthorization may omit it.
        let clientID = callback["client_id"] ?? issuedClientID ?? ""
        guard !clientID.isEmpty, clientID != "dynamic_agent_client" else { throw EngineError.plan("Sign-in failed: OpenAI didn't register Parley.") }

        let tokens = try await tokenRequest([
            "grant_type": "authorization_code", "client_id": clientID, "code": code,
            "code_verifier": verifier, "redirect_uri": redirect, "resource": resource,
        ])
        // ID token came straight from the token endpoint over TLS, so its claims are checked here and
        // its signature is not (OIDC Core 3.1.3.7). ponytail: verify against the JWKS if tokens ever arrive another way.
        let claims = jwtClaims(tokens.id_token ?? "")
        let audience = (claims["aud"] as? String).map { [$0] } ?? (claims["aud"] as? [String]) ?? []
        guard claims["iss"] as? String == issuer, claims["nonce"] as? String == nonce, audience.contains(clientID),
              (claims["exp"] as? Double).map({ Date(timeIntervalSince1970: $0) > .now }) ?? false
        else { throw EngineError.plan("Sign-in failed: the ID token didn't check out. Try again.") }

        issuedClientID = clientID
        let new = Session(clientID: clientID, accessToken: tokens.access_token, refreshToken: tokens.refresh_token ?? "",
                          idToken: tokens.id_token ?? "", expiresAt: .now.addingTimeInterval(tokens.expires_in ?? 3600),
                          scopes: tokens.scope.split(separator: " ").map(String.init), email: claims["email"] as? String)
        session = new
        guard session != nil else { throw EngineError.plan("Signed in, but Keychain didn't save the session. Try again.") }
        return new
    }

    /// Revokes the refresh token and forgets the session. The registered client id is kept.
    static func signOut() async {
        if let current = session {
            var request = URLRequest(url: revokeURL)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = form(["token": current.refreshToken, "token_type_hint": "refresh_token", "client_id": current.clientID])
            for attempt in 0..<3 { // retried on network errors and 5xx, as OpenAI's DevKit does
                if let (_, response) = try? await URLSession.shared.data(for: request),
                   ((response as? HTTPURLResponse)?.statusCode ?? 500) < 500 { break }
                try? await Task.sleep(for: .seconds(attempt + 1))
            }
        }
        session = nil
    }

    // MARK: Tokens

    private struct Tokens: Decodable {
        var access_token: String
        var refresh_token: String?
        var id_token: String?
        var expires_in: Double?
        var scope: String
    }

    private static var refreshing: Task<Session, Error>?

    /// A usable session, refreshed when the access token is about to expire.
    static func validSession() async throws -> Session {
        guard let current = session else { throw EngineError.signInNeeded }
        guard current.canUsePlan else { throw EngineError.planScopeMissing }
        if current.expiresAt.timeIntervalSinceNow > 60 { return current }
        return try await refresh(current)
    }

    /// Every refresh goes through here: each one rotates the refresh token, so two at once would
    /// reuse it and OpenAI would end the session. A caller that arrives mid-refresh shares its result.
    static func refresh(_ current: Session) async throws -> Session {
        if let refreshing { return try await refreshing.value }
        let task = Task { try await rotate(current) }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private static func rotate(_ current: Session) async throws -> Session {
        do {
            let tokens = try await tokenRequest([
                "grant_type": "refresh_token", "client_id": current.clientID,
                "refresh_token": current.refreshToken, "resource": resource,
            ])
            var next = current
            next.accessToken = tokens.access_token
            next.refreshToken = tokens.refresh_token ?? current.refreshToken
            if let id = tokens.id_token { next.idToken = id }
            next.expiresAt = .now.addingTimeInterval(tokens.expires_in ?? 3600)
            next.scopes = tokens.scope.split(separator: " ").map(String.init)
            session = next
            return next
        } catch let error as TokenError where error.endsSession {
            // Expired, revoked or reused refresh token: sign in again with the saved client id.
            session = nil
            throw EngineError.signInNeeded
        }
    }

    struct TokenError: Error {
        var code: String
        var endsSession: Bool {
            ["invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
             "refresh_token_invalidated", "refresh_token_reused"].contains(code)
        }
    }

    private static func tokenRequest(_ fields: [String: String]) async throws -> Tokens {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form(fields)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            struct Failure: Decodable { var error: String? }
            throw TokenError(code: (try? JSONDecoder().decode(Failure.self, from: data))?.error ?? "unknown")
        }
        return try JSONDecoder().decode(Tokens.self, from: data)
    }

    // MARK: Models

    /// The models this account may use (GET /v1/models, entries with visibility "list").
    static func models() async throws -> [String] {
        let current = try await validSession()
        var request = URLRequest(url: URL(string: "\(resource)/models")!)
        request.setValue("Bearer \(current.accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw PlanErrors.error(status: status, body: String(decoding: data, as: UTF8.self)) }
        struct List: Decodable { struct Model: Decodable { var slug: String; var visibility: String? }; var models: [Model] }
        return try JSONDecoder().decode(List.self, from: data).models.filter { $0.visibility == "list" }.map(\.slug)
    }

    // MARK: Helpers

    static func form(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func randomToken(_ bytes: Int) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return base64url(data)
    }

    static func jwtClaims(_ token: String) -> [String: Any] {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return [:] }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}

#if !os(macOS)
private final class SignInAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}
#endif

/// OpenAI's subscription-sharing error codes, mapped to what the user should do.
enum PlanErrors {
    private static func known(code: String?, message: String) -> EngineError? {
        switch code {
        case "subscription_sharing_usage_limit_exceeded": .planLimit
        case "subscription_sharing_user_not_eligible": .plan("Your ChatGPT plan can't be used in other apps. Plan usage needs ChatGPT Plus or Pro.")
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable": .planBusy
        case "subscription_sharing_invalid_user": .signInNeeded
        case "subscription_sharing_unsupported_capability": .plan("ChatGPT plan usage doesn't support this request: \(message)")
        default: nil
        }
    }

    /// An error event inside a stream, which has no HTTP status to show.
    static func map(code: String?, message: String) -> EngineError {
        known(code: code, message: message) ?? .plan(message.isEmpty ? (code ?? "ChatGPT plan request failed.") : message)
    }

    /// Error bodies come as {"error":{"code","message"}} or, from direct admission, {"detail": "…"}.
    static func error(status: Int, body: String) -> EngineError {
        struct Body: Decodable { struct E: Decodable { var code: String?; var message: String? }; var error: E?; var detail: String? }
        let parsed = try? JSONDecoder().decode(Body.self, from: Data(body.utf8))
        let message = parsed?.error?.message ?? parsed?.detail ?? ""
        // A bare 401 is an expired or revoked token: the stream refreshes once, then asks for sign-in.
        return known(code: parsed?.error?.code, message: message) ?? (status == 401 ? .signInNeeded : .http(status, message))
    }
}

/// A one-shot HTTP listener on 127.0.0.1 for the OAuth redirect.
final class LoopbackServer {
    let port: UInt16
    private let listener: NWListener
    private var starting: CheckedContinuation<Void, Error>?
    private var continuation: CheckedContinuation<[String: String], Error>?
    /// A redirect that arrived before waitForCallback.
    private var early: Result<[String: String], Error>?

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
    }

    /// Listens on the first free port. OpenAI's examples use 1455, which Codex's own sign-in also takes;
    /// only the port may vary between sign-ins. A busy port shows only once the listener starts.
    static func start() async throws -> LoopbackServer {
        var lastError: Error?
        for candidate in [UInt16(1455), 1456, 1457, 1458, 1459] {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: candidate)!)
            do {
                let server = LoopbackServer(listener: try NWListener(using: parameters), port: candidate)
                try await server.listen()
                return server
            } catch { lastError = error }
        }
        throw lastError ?? EngineError.plan("Couldn't open a local port for sign-in.")
    }

    private func listen() async throws {
        try await withCheckedThrowingContinuation { started in
            starting = started
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.handle(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated { self?.changed(state) }
            }
            listener.start(queue: .main)
        }
    }

    private func changed(_ state: NWListener.State) {
        switch state {
        case .ready:
            starting?.resume()
            starting = nil
        case .failed(let error), .waiting(let error):
            guard let starting else { return finish(.failure(error)) }
            self.starting = nil
            listener.cancel()
            starting.resume(throwing: error)
        default: break
        }
    }

    func waitForCallback() async throws -> [String: String] {
        try await withCheckedThrowingContinuation { continuation in
            if let early { return continuation.resume(with: early) }
            self.continuation = continuation
            // Give up after five minutes, so an abandoned browser tab doesn't hold the port forever.
            DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in
                self?.finish(.failure(EngineError.plan("Sign-in timed out. Try again.")))
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                guard let url = URL(string: "http://127.0.0.1\(target)"), url.path == ChatGPTAccount.callbackPath else {
                    connection.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8),
                                    completion: .contentProcessed { _ in connection.cancel() })
                    return
                }
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let page = "<!doctype html><meta charset=utf-8><title>Parley</title><body style=\"font:16px -apple-system;margin:40px\">You're signed in. You can close this tab and go back to Parley.</body>"
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\n\r\n\(page)"
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                self?.finish(.success(Dictionary(items.compactMap { item in item.value.map { (item.name, $0) } }, uniquingKeysWith: { a, _ in a })))
            }
        }
    }

    private func finish(_ result: Result<[String: String], Error>) {
        guard let continuation else {
            if early == nil { early = result }
            return
        }
        self.continuation = nil
        continuation.resume(with: result)
    }

    func stop() {
        listener.cancel()
        finish(.failure(EngineError.plan("Sign-in was cancelled.")))
    }
}

/// Translation on the ChatGPT plan: POST /v1/responses with store false and stream true, as the
/// plan-usage preview requires. Success means a response.completed event.
enum ChatGPTPlan {
    private static var defaultModel: String?

    static func parse(_ line: String) throws -> SSE.Event {
        guard line.hasPrefix("data:") else { return .none }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        struct Event: Decodable {
            struct Failure: Decodable { var code: String?; var message: String? }
            struct Response: Decodable { var error: Failure?; var incomplete_details: [String: String]? }
            var type: String
            var delta: String?
            var code: String?
            var message: String?
            var error: Failure?
            var response: Response?
        }
        let event = try JSONDecoder().decode(Event.self, from: Data(payload.utf8))
        switch event.type {
        case "response.output_text.delta": return .text(event.delta ?? "")
        case "response.completed": return .done
        case "response.failed":
            throw PlanErrors.map(code: event.response?.error?.code, message: event.response?.error?.message ?? "")
        case "response.incomplete" where event.response?.incomplete_details?["reason"] == "max_output_tokens":
            return .cutOff("")
        case "response.incomplete":
            throw EngineError.plan("The translation stopped early (\(event.response?.incomplete_details?["reason"] ?? "incomplete")).")
        case "error":
            throw PlanErrors.map(code: event.code ?? event.error?.code, message: event.message ?? event.error?.message ?? "")
        default: return .none
        }
    }

    static func stream(model: String, system: String, text: String) -> AsyncThrowingStream<Piece, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var retries = 0, refreshed = false
                    while true {
                        let session = try await ChatGPTAccount.validSession()
                        let chosen = model.isEmpty ? try await firstModel() : model
                        var request = URLRequest(url: URL(string: "\(ChatGPTAccount.resource)/responses")!)
                        request.httpMethod = "POST"
                        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        request.httpBody = try JSONSerialization.data(withJSONObject: [
                            "model": chosen, "instructions": system, "store": false, "stream": true,
                            "input": [["role": "user", "content": text]],
                        ])
                        let (bytes, response) = try await URLSession.shared.bytes(for: request)
                        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                        var failure: EngineError?
                        var yielded = false, completed = false
                        if status != 200 {
                            var body = ""
                            for try await line in bytes.lines { body += line }
                            failure = PlanErrors.error(status: status, body: body)
                        } else {
                            do {
                                read: for try await line in bytes.lines {
                                    if let usage = SSE.usage(line) { continuation.yield(.usage(usage)) }
                                    switch try parse(line) {
                                    case .text(let piece): yielded = true; continuation.yield(.text(piece))
                                    case .done: completed = true; break read
                                    case .cutOff(let tail):
                                        if !tail.isEmpty { continuation.yield(.text(tail)) }
                                        failure = .cutOff; break read
                                    case .none: continue
                                    }
                                }
                            } catch let error as EngineError { failure = error }
                        }
                        if completed { continuation.finish(); return }
                        let error = failure ?? .plan("The translation stopped before it finished. Try again.")
                        // A rejected token gets one refresh; sign-in is asked for only if that fails.
                        if error == .signInNeeded, !refreshed, !yielded, let current = ChatGPTAccount.session {
                            refreshed = true
                            _ = try await ChatGPTAccount.refresh(current)
                            continue
                        }
                        // Temporarily unavailable: bounded backoff, and only before any text was shown.
                        if error == .planBusy, !yielded, retries < 2 {
                            retries += 1
                            try await Task.sleep(for: .seconds(retries == 1 ? 2 : 6))
                            continue
                        }
                        throw error
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The account's first listed model when none is chosen. Slugs aren't hard-coded: they vary by account.
    static func firstModel() async throws -> String {
        if let defaultModel { return defaultModel }
        guard let first = try await ChatGPTAccount.models().first else { throw EngineError.noModel(.chatGPT) }
        defaultModel = first
        return first
    }

    static func forgetModel() { defaultModel = nil }
}
