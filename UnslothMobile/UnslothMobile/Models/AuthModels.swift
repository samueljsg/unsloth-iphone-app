import Foundation

// MARK: - Flexible JSON Value for dynamic FastAPI fields

enum JSONValue: Codable, Hashable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .bool(let b): try container.encode(b)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null: try container.encodeNil()
        }
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }

    var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    var prettyString: String {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(format: "%.4g", d)
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        case .array, .object:
            if let data = try? JSONEncoder().encode(self),
               let jsonObj = try? JSONSerialization.jsonObject(with: data),
               let pretty = try? JSONSerialization.data(withJSONObject: jsonObj, options: [.prettyPrinted, .sortedKeys]),
               let str = String(data: pretty, encoding: .utf8) {
                return str
            }
            return "{}"
        }
    }
}

// MARK: - /api/auth/*

struct AuthStatusResponse: Codable, Sendable {
    let initialized: Bool
    let default_username: String?
    let login_mode: String?
    let full_access: Bool?
    let requires_password_change: Bool?
    let bootstrap_deadline_seconds: Int?
}

struct AuthLoginRequest: Encodable, Sendable {
    let username: String
    let password: String
}

struct RefreshTokenRequest: Encodable, Sendable {
    let refresh_token: String
}

struct ChangePasswordRequest: Encodable, Sendable {
    let current_password: String
    let new_password: String
}

struct TokenResponse: Codable, Sendable {
    let access_token: String
    let refresh_token: String
    let token_type: String
    let must_change_password: Bool?
    let account_id: String?
}

struct AuthIdentityResponse: Codable, Sendable {
    let username: String?
    let account_id: String?
    let role: String?
    let display_name: String?
}

struct ApiKeyItem: Codable, Identifiable, Sendable {
    let id: Int
    let name: String
    let key_prefix: String
    let created_at: String
    let last_used_at: String?
    let expires_at: String?
    let is_active: Bool
    let access: String?
    let purpose: String?
}

struct ApiKeyListResponse: Codable, Sendable {
    let keys: [ApiKeyItem]?
    let api_keys: [ApiKeyItem]?

    var allKeys: [ApiKeyItem] {
        keys ?? api_keys ?? []
    }
}

struct CreateApiKeyRequest: Encodable, Sendable {
    let name: String
    let expires_in_days: Int?
    let access: String
}

struct CreateApiKeyResponse: Codable, Sendable {
    let id: Int?
    let name: String?
    let key: String?
    let raw_key: String?
    let api_key: String?

    var resolvedSecret: String? {
        key ?? raw_key ?? api_key
    }
}
