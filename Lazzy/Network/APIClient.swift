import Foundation

enum APIError: LocalizedError {
    case network(URLError)
    case server(status: Int, message: String?)
    case invalidResponse
    case notLoggedIn

    var errorDescription: String? {
        switch self {
        case .network(let error):
            return "Impossible de joindre le serveur Lazzy (code \(error.code.rawValue)). Vérifie que tu es sur le Wi-Fi de l’école ou sur le VPN."
        case .server(let status, let message):
            if let message, !message.isEmpty { return message }
            switch status {
            case 401: return "Ta session a expiré. Reconnecte-toi."
            case 403: return "Tu n’as pas le droit de faire cette action."
            case 404: return "Élément introuvable."
            case 409: return "Ce pseudo ou cet e-mail est déjà utilisé."
            default: return "Erreur du serveur (\(status))."
            }
        case .invalidResponse:
            return "Réponse du serveur inattendue."
        case .notLoggedIn:
            return "Connecte-toi pour continuer."
        }
    }
}

/// Point d'accès unique à l'API Lazzy. L'iPhone ne parle qu'à l'API, jamais à MySQL.
@MainActor
final class APIClient {
    static let shared = APIClient()
    static let baseURL = URL(string: "http://10.3.16.176")!

    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        session = URLSession(configuration: configuration)
    }

    // MARK: Méthodes génériques

    func get<Response: Decodable>(_ path: String, auth: Bool = true) async throws -> Response {
        try decode(await send("GET", path, body: nil, auth: auth))
    }

    func post<Body: Encodable, Response: Decodable>(_ path: String, _ body: Body, auth: Bool = true) async throws -> Response {
        try decode(await send("POST", path, body: try encoder.encode(body), auth: auth))
    }

    /// Pour les routes qui ne renvoient rien (réponse 204).
    @discardableResult
    func send(_ method: String, _ path: String, body: Data? = nil, auth: Bool = true) async throws -> Data {
        guard let url = URL(string: path, relativeTo: Self.baseURL) else { throw APIError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if auth {
            guard let token = SessionStore.shared.token else { throw APIError.notLoggedIn }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIError.network(error)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            // Jeton expiré ou invalide : on oublie la session, l'écran de connexion réapparaît.
            if http.statusCode == 401, auth { SessionStore.shared.logOut() }
            throw APIError.server(status: http.statusCode, message: Self.message(from: data))
        }
        return data
    }

    private func decode<Response: Decodable>(_ data: Data) throws -> Response {
        do { return try decoder.decode(Response.self, from: data) }
        catch { throw APIError.invalidResponse }
    }

    private static func message(from data: Data) -> String? {
        guard let error = try? JSONDecoder().decode(ServerError.self, from: data) else { return nil }
        if let field = error.errors?.compactMap(\.defaultMessage).first { return field }
        return error.message
    }
}

// MARK: Routes de l'API

extension APIClient {
    func register(username: String, email: String, password: String) async throws {
        let token: TokenResponse = try await post("/auth/register",
            RegisterRequest(username: username, email: email, password: password), auth: false)
        SessionStore.shared.save(token: token.accessToken)
    }

    func login(username: String, password: String) async throws {
        let token: TokenResponse = try await post("/auth/login",
            LoginRequest(username: username, password: password), auth: false)
        SessionStore.shared.save(token: token.accessToken)
    }

    func me() async throws -> ProfileResponse {
        try await get("/users/me")
    }
}
