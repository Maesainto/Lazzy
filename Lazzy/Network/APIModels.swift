import Foundation

// Modèles JSON de l'API Lazzy (contrat : http://10.3.16.176/docs).
// Les noms des propriétés correspondent exactement aux champs JSON.
// Les champs facultatifs (?) évitent qu'une réponse incomplète fasse échouer tout le décodage.

// MARK: Compte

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
    let bio: String?
    let trophies: [String]?
    let equippedTrophy: String?
}

struct ProfileUpdate: Encodable {
    let bio: String?
}

struct TrophiesUpdate: Encodable {
    let earned: [String]
    let equipped: String?
}

/// Réponse des envois de photos : adresse de l'image sur le serveur.
struct UrlResponse: Decodable {
    let url: String?
}

struct UserSummary: Decodable, Hashable {
    let id: Int64
    let username: String
    let avatarUrl: String?
}

// MARK: Pas

/// Un jour de pas. `day` est au format "2026-12-02", dans le fuseau de l'iPhone.
struct StepDay: Codable {
    let day: String
    let steps: Int

    init(day: String, steps: Int) {
        self.day = day
        self.steps = steps
    }

    /// Construit le jour à partir d'une date et d'un total Santé (borné à 0…150 000, comme le serveur).
    init(date: Date, steps: Double, calendar: Calendar) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        day = formatter.string(from: date)
        self.steps = steps.isFinite ? Int(min(max(steps.rounded(), 0), 150_000)) : 0
    }
}

struct StepSyncRequest: Encodable {
    let days: [StepDay]
}

struct StepSyncResponse: Decodable {
    let accepted: [String]?
    let rejected: [String]?
}

// MARK: Amis

struct FriendRequestCreate: Encodable {
    let username: String
}

// MARK: Groupes

struct GroupSummary: Decodable {
    let id: Int64
    let name: String
    let dailyGoal: Int
    let isAdmin: Bool?
    let membersCount: Int64?
    let photoUrl: String?
}

struct GroupCreate: Encodable {
    let name: String
    let dailyGoal: Int
}

struct GroupDetail: Decodable {
    let id: Int64
    let name: String
    let dailyGoal: Int
    let adminId: Int64?
    let leaderboard: [LeaderboardRow]?
    let photoUrl: String?
}

struct LeaderboardRow: Decodable {
    let user: UserSummary
    let stepsToday: Int?
    let goalReached: Bool?
    let isAdmin: Bool?
}

struct GoalUpdate: Encodable {
    let dailyGoal: Int
}

struct InviteRequest: Encodable {
    let userId: Int64
}

struct InvitationResponse: Decodable {
    let groupId: Int64
    let groupName: String
    let dailyGoal: Int
    let admin: UserSummary?
}

// MARK: Erreurs

/// Corps d'erreur renvoyé par Spring Boot (message et erreurs de validation).
struct ServerError: Decodable {
    struct FieldError: Decodable {
        let field: String?
        let defaultMessage: String?
    }
    let message: String?
    let errors: [FieldError]?
}
