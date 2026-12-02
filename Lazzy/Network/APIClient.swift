import UIKit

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
            case 409: return "Cette action a déjà été faite (doublon)."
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

    /// Requête avec un corps JSON, pour les routes qui ne renvoient rien (réponse 201 ou 204 vide).
    func sendJSON<Body: Encodable>(_ method: String, _ path: String, _ body: Body) async throws {
        try await send(method, path, body: try encoder.encode(body))
    }

    /// Requête brute. Renvoie le corps de la réponse (souvent vide pour 204).
    @discardableResult
    func send(_ method: String, _ path: String, body: Data? = nil, contentType: String = "application/json",
              auth: Bool = true) async throws -> Data {
        guard let url = URL(string: path, relativeTo: Self.baseURL) else { throw APIError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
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
            // Jeton expiré ou invalide : on oublie la session, l'écran de bienvenue réapparaît.
            if http.statusCode == 401, auth { SessionStore.shared.logOut() }
            throw APIError.server(status: http.statusCode, message: Self.message(from: data))
        }
        return data
    }

    /// Envoi d'une image JPEG en multipart/form-data, dans le champ « file » attendu par le serveur.
    func uploadJPEG<Response: Decodable>(_ path: String, image: UIImage) async throws -> Response {
        guard let jpeg = Self.resized(image, maxSide: 1024).jpegData(compressionQuality: 0.8) else {
            throw APIError.invalidResponse
        }
        let boundary = "Lazzy-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"photo.jpg\"\r\n".utf8))
        body.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return try decode(await send("POST", path, body: body, contentType: "multipart/form-data; boundary=\(boundary)"))
    }

    /// Réduit une photo (au plus 1024 px de côté) pour rester sous la limite de 5 Mo du serveur.
    private static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let largest = max(image.size.width, image.size.height)
        guard largest > maxSide else { return image }
        let scale = maxSide / largest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private let imageCache = NSCache<NSString, UIImage>()

    /// Télécharge une image publiée par le serveur (photo de profil, preuve…), avec un cache en mémoire.
    func image(at path: String?) async -> UIImage? {
        guard let path, !path.isEmpty, let url = URL(string: path, relativeTo: Self.baseURL) else { return nil }
        let key = url.absoluteString as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        // Les preuves du mur sont protégées : on envoie le jeton de connexion.
        var request = URLRequest(url: url)
        if let token = SessionStore.shared.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let result = try? await session.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: result.0) else { return nil }
        imageCache.setObject(image, forKey: key)
        return image
    }

    /// POST sans corps qui renvoie du JSON (ex. lancer une tomate).
    func postEmpty<Response: Decodable>(_ path: String) async throws -> Response {
        try decode(await send("POST", path))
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

// MARK: Routes de l'API (voir le contrat sur http://10.3.16.176/docs)

extension APIClient {
    // Compte et profils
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

    func profile(userID: Int64) async throws -> ProfileResponse {
        try await get("/users/\(userID)")
    }

    func updateProfile(bio: String) async throws {
        try await sendJSON("PATCH", "/users/me", ProfileUpdate(bio: bio))
    }

    func updateTrophies(earned: [String], equipped: String?) async throws {
        try await sendJSON("PUT", "/users/me/trophies", TrophiesUpdate(earned: earned, equipped: equipped))
    }

    /// Envoie mes trophées (calculés sur l'iPhone à partir de Santé) et mon badge équipé.
    func syncMyTrophies() async throws {
        let store = TrophyStore.shared
        try await updateTrophies(earned: store.earned.map(\.id), equipped: store.equipped?.id)
    }

    /// Remplace ma photo de profil sur le serveur. Renvoie son adresse.
    @discardableResult
    func uploadAvatar(_ image: UIImage) async throws -> String? {
        let response: UrlResponse = try await uploadJPEG("/users/me/avatar", image: image)
        return response.url
    }

    // Pas
    func syncSteps(_ days: [StepDay]) async throws -> StepSyncResponse {
        try await post("/steps/sync", StepSyncRequest(days: days))
    }

    // Amis
    func friends() async throws -> [UserSummary] {
        try await get("/friends")
    }

    func friendRequests() async throws -> [UserSummary] {
        try await get("/friends/requests")
    }

    func sendFriendRequest(to username: String) async throws {
        try await sendJSON("POST", "/friends/requests", FriendRequestCreate(username: username))
    }

    func acceptFriendRequest(from userID: Int64) async throws {
        try await send("POST", "/friends/requests/\(userID)/accept")
    }

    func declineFriendRequest(from userID: Int64) async throws {
        try await send("POST", "/friends/requests/\(userID)/decline")
    }

    func removeFriend(_ userID: Int64) async throws {
        try await send("DELETE", "/friends/\(userID)")
    }

    // Groupes
    func groups() async throws -> [GroupSummary] {
        try await get("/groups")
    }

    func createGroup(name: String, dailyGoal: Int) async throws -> GroupSummary {
        try await post("/groups", GroupCreate(name: name, dailyGoal: dailyGoal))
    }

    func group(_ groupID: Int64) async throws -> GroupDetail {
        try await get("/groups/\(groupID)")
    }

    func updateGoal(groupID: Int64, dailyGoal: Int) async throws {
        try await sendJSON("PATCH", "/groups/\(groupID)", GoalUpdate(dailyGoal: dailyGoal))
    }

    /// Photo du groupe, visible par tous les membres (réservé à l'admin).
    @discardableResult
    func uploadGroupPhoto(groupID: Int64, image: UIImage) async throws -> String? {
        let response: UrlResponse = try await uploadJPEG("/groups/\(groupID)/photo", image: image)
        return response.url
    }

    func deleteGroup(_ groupID: Int64) async throws {
        try await send("DELETE", "/groups/\(groupID)")
    }

    func leaveGroup(_ groupID: Int64) async throws {
        try await send("POST", "/groups/\(groupID)/leave")
    }

    func removeMember(_ memberID: Int64, from groupID: Int64) async throws {
        try await send("DELETE", "/groups/\(groupID)/members/\(memberID)")
    }

    func invite(_ userID: Int64, to groupID: Int64) async throws {
        try await sendJSON("POST", "/groups/\(groupID)/invitations", InviteRequest(userId: userID))
    }

    func groupInvitations() async throws -> [InvitationResponse] {
        try await get("/groups/invitations")
    }

    func acceptInvitation(groupID: Int64) async throws {
        try await send("POST", "/groups/\(groupID)/invitations/accept")
    }

    func declineInvitation(groupID: Int64) async throws {
        try await send("POST", "/groups/\(groupID)/invitations/decline")
    }

    // Mur de la honte
    /// Preuves de moins de 24 h de tous mes groupes.
    func shameWall() async throws -> [ShameEntryResponse] {
        try await get("/shame/wall")
    }

    /// Mes gages qui attendent encore une preuve photo.
    func myPendingGages() async throws -> [ShameEntryResponse] {
        try await get("/shame/me")
    }

    @discardableResult
    func uploadProof(shameID: Int64, image: UIImage) async throws -> String? {
        let response: UrlResponse = try await uploadJPEG("/shame/\(shameID)/proof", image: image)
        return response.url
    }

    func throwTomato(at shameID: Int64) async throws -> TomatoResponse {
        try await postEmpty("/shame/\(shameID)/tomato")
    }
}
