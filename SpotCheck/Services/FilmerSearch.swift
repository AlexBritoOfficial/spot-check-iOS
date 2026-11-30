import Foundation
import Supabase

/// A `profiles` row found by the credit picker.
struct FilmerSearchRow: Decodable, Equatable, Sendable {
    let id: UUID
    let username: String
    let firstName: String?
    let lastName: String?
    let avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case firstName = "first_name"
        case lastName = "last_name"
        case avatarURL = "avatar_url"
    }

    /// "Rider Okafor", or the username when they gave no name.
    var creditedFilmer: CreditedFilmer {
        let fullName = [firstName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return CreditedFilmer(id: id, name: fullName.isEmpty ? username : fullName, avatarURL: avatarURL)
    }
}

/// Finds active filmers to credit on a clip. The clips table refuses a
/// credit for anyone else (`enforce_clip_credit`), so only they are offered.
struct FilmerSearch {
    var client: SupabaseClient = SupabaseClientProvider.shared

    /// `*text*` for PostgREST's `ilike`, with the characters that are filter
    /// syntax removed; nil when nothing searchable is left.
    static func pattern(for text: String) -> String? {
        let syntax = CharacterSet(charactersIn: ",()*%\\\"")
        let cleaned = String(text.unicodeScalars.filter { !syntax.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : "*\(cleaned)*"
    }

    func filmers(matching text: String, limit: Int = 20) async throws -> [CreditedFilmer] {
        guard let pattern = Self.pattern(for: text) else { return [] }
        let rows: [FilmerSearchRow] = try await client
            .from("profiles")
            // `!inner` keeps only profiles that have a matching capability row.
            .select("id,username,first_name,last_name,avatar_url,profile_capabilities!inner(capability,status)")
            .eq("profile_capabilities.capability", value: "filmer")
            .eq("profile_capabilities.status", value: "active")
            .or("username.ilike.\(pattern),first_name.ilike.\(pattern),last_name.ilike.\(pattern)")
            .limit(limit)
            .execute()
            .value
        return rows.map(\.creditedFilmer)
    }
}
