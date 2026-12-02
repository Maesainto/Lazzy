import Foundation

// Modèles JSON de l'API Lazzy (contrat : http://10.3.16.176/docs).
// Les noms des propriétés correspondent exactement aux champs JSON.

struct RegisterRequest: Encodable {
    let username: String
    let email: String
    let password: String
}

struct LoginRequest: Encodable {
    let username: String
    let password: String
}

struct TokenResponse: Decodable {
    let accessToken: String
    let tokenType: String?
}

struct ProfileResponse: Decodable {
    let id: Int64
    let username: String
    let email: String?
    let avatarUrl: String?
    let stepsToday: Int?
    let average7Days: Int64?
    let shameCount: Int64?
    let tomatoesReceived: Int64?
}

struct UserSummary: Decodable, Hashable {
    let id: Int64
    let username: String
    let avatarUrl: String?
}

/// Corps d'erreur renvoyé par Spring Boot (message et erreurs de validation).
struct ServerError: Decodable {
    struct FieldError: Decodable {
        let field: String?
        let defaultMessage: String?
    }
    let message: String?
    let errors: [FieldError]?
}
