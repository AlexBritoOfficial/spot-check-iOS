import Foundation

/// The part of `public.filmer_profiles` a filmer's public profile shows.
/// Every signed-in user can read the row (`20261124120003_roles_rls.sql`).
struct FilmerProfileDetails: Codable, Equatable, Sendable {
    let gear: [String]
    let styles: [String]
    let hourlyRateCents: Int?
    let parkDropInCents: Int?
    let backgroundCheckStatus: ReviewStatus
    let wentLiveAt: Date?
    let pausedAt: Date?

    enum CodingKeys: String, CodingKey {
        case gear
        case styles
        case hourlyRateCents = "hourly_rate_cents"
        case parkDropInCents = "park_drop_in_cents"
        case backgroundCheckStatus = "background_check_status"
        case wentLiveAt = "went_live_at"
        case pausedAt = "paused_at"
    }

    static let columns =
        "gear,styles,hourly_rate_cents,park_drop_in_cents,background_check_status,went_live_at,paused_at"
}

/// Everything ProProfileScreen shows about one filmer: their `profiles` row
/// and their `filmer_profiles` row.
struct FilmerPublicProfile: Equatable, Sendable {
    let profile: Profile
    let details: FilmerProfileDetails

    var id: UUID { profile.id }

    /// "Rider Okafor", or the username when they gave no name.
    var displayName: String {
        let fullName = [profile.firstName, profile.lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return fullName.isEmpty ? profile.username : fullName
    }

    var initial: String { displayName.first.map { String($0).uppercased() } ?? "" }

    /// "@rider.okafor · Boston", dropping the city when there isn't one.
    var subtitle: String {
        profile.homeCity.isEmpty ? profile.handle : "\(profile.handle) · \(profile.homeCity)"
    }

    /// "from $40": the cheaper of the two rates, as the card's price tag.
    var startingPriceText: String? {
        [details.hourlyRateCents, details.parkDropInCents]
            .compactMap { $0 }
            .min()
            .map { "from \(Money.dollars($0))" }
    }

    var isBackgroundChecked: Bool { details.backgroundCheckStatus == .passed }

    /// Live and not paused: `filmer_go_live()` has run and strikes haven't
    /// paused them, so a request named for them can be accepted.
    var isTakingRequests: Bool { details.wentLiveAt != nil && details.pausedAt == nil }

    func primaryAction(viewerID: UUID?) -> ProProfilePrimaryAction {
        if viewerID == profile.id { return .editProfile }
        guard isTakingRequests else { return .notTakingRequests }
        return .requestSession(FilmBookingScreen.RequestedFilmer(id: profile.id, name: displayName))
    }
}

/// The button under the filmer's prices.
enum ProProfilePrimaryAction: Equatable {
    /// A skater opens booking with the request named for this filmer.
    case requestSession(FilmBookingScreen.RequestedFilmer)
    /// The filmer is looking at their own profile.
    case editProfile
    case notTakingRequests
}

/// What a filmer may change on their own `profiles` row from their profile.
/// Column-level grants allow exactly these and a few more
/// (`20261124120003_roles_rls.sql`).
struct ProfileBasicsUpdate: Encodable, Equatable, Sendable {
    let firstName: String?
    let lastName: String?
    let homeCity: String
    /// Set only when a new photo was uploaded; nil leaves the current one.
    var avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case firstName = "first_name"
        case lastName = "last_name"
        case homeCity = "home_city"
        case avatarURL = "avatar_url"
    }

    // Explicit: a cleared name must be sent as null to clear it, while a
    // missing photo must be left out so it doesn't wipe the current one.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(firstName, forKey: .firstName)
        try container.encode(lastName, forKey: .lastName)
        try container.encode(homeCity, forKey: .homeCity)
        try container.encodeIfPresent(avatarURL, forKey: .avatarURL)
    }
}

/// What a filmer may change on their own `filmer_profiles` row.
struct FilmerProfileUpdate: Encodable, Equatable, Sendable {
    let gear: [String]
    let styles: [String]
    let hourlyRateCents: Int
    let parkDropInCents: Int?

    enum CodingKeys: String, CodingKey {
        case gear
        case styles
        case hourlyRateCents = "hourly_rate_cents"
        case parkDropInCents = "park_drop_in_cents"
    }

    // Explicit so a cleared park drop-in rate is saved as null, not skipped.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(gear, forKey: .gear)
        try container.encode(styles, forKey: .styles)
        try container.encode(hourlyRateCents, forKey: .hourlyRateCents)
        try container.encode(parkDropInCents, forKey: .parkDropInCents)
    }
}
