import Foundation
import Observation

/// A price typed into the edit form, in dollars.
enum DollarAmount: Equatable {
    case empty
    case valid(Int)
    case invalid

    /// "60", "$60.50" or "1,200" → cents. Zero, negatives and fractions of a
    /// cent are invalid.
    static func cents(from text: String) -> DollarAmount {
        let digits = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
        guard !digits.isEmpty else { return .empty }
        // Decimal, not Double, so "60.10" is exactly 6010 cents.
        guard digits.allSatisfy({ $0.isNumber || $0 == "." }),
              let dollars = Decimal(string: digits, locale: Locale(identifier: "en_US")),
              dollars > 0
        else { return .invalid }
        let cents = dollars * 100
        var whole = cents
        var rounded = Decimal()
        NSDecimalRound(&rounded, &whole, 0, .plain)
        guard rounded == cents else { return .invalid }
        return .valid(NSDecimalNumber(decimal: rounded).intValue)
    }

    /// The form's text for a saved rate: "60", or "60.50" when there are cents.
    static func text(fromCents cents: Int?) -> String {
        guard let cents else { return "" }
        return cents % 100 == 0 ? "\(cents / 100)" : String(format: "%d.%02d", cents / 100, cents % 100)
    }
}

/// The filmer's edit form for their own profile: name, city, gear, styles
/// and rates (Alex, 2026-11-29). The photo is picked separately, because it
/// is uploaded before anything is saved.
struct FilmerProfileEditDraft: Equatable {
    var firstName: String
    var lastName: String
    var homeCity: String
    var gear: Set<String>
    var styles: Set<String>
    var hourlyRateText: String
    var parkDropInText: String

    /// The application screen's options, plus anything saved that isn't one
    /// of them, so saving never drops it.
    let gearOptions: [String]
    let styleOptions: [String]

    init(profile: FilmerPublicProfile) {
        firstName = profile.profile.firstName ?? ""
        lastName = profile.profile.lastName ?? ""
        homeCity = profile.profile.homeCity
        gear = Set(profile.details.gear)
        styles = Set(profile.details.styles)
        hourlyRateText = DollarAmount.text(fromCents: profile.details.hourlyRateCents)
        parkDropInText = DollarAmount.text(fromCents: profile.details.parkDropInCents)
        gearOptions = Self.options(FilmerApplicationDraft.gearOptions, keeping: profile.details.gear)
        styleOptions = Self.options(FilmerApplicationDraft.styleOptions, keeping: profile.details.styles)
    }

    static let hourlyRateRequiredMessage = "Set an hourly rate so skaters can book you."
    static let invalidPriceMessage = "Enter prices in dollars, like 60 or 60.50."

    var validationMessage: String? {
        let hourly = DollarAmount.cents(from: hourlyRateText)
        let parkDropIn = DollarAmount.cents(from: parkDropInText)
        if hourly == .invalid || parkDropIn == .invalid { return Self.invalidPriceMessage }
        // `filmer_go_live()` refuses anyone without one, and named requests
        // are priced from it.
        if hourly == .empty { return Self.hourlyRateRequiredMessage }
        return nil
    }

    /// Nil while the form is invalid.
    var changes: FilmerProfileChanges? {
        guard validationMessage == nil,
              case .valid(let hourlyCents) = DollarAmount.cents(from: hourlyRateText)
        else { return nil }
        let parkDropInCents: Int? = if case .valid(let cents) = DollarAmount.cents(from: parkDropInText) {
            cents
        } else {
            nil
        }
        return FilmerProfileChanges(
            profile: ProfileBasicsUpdate(
                firstName: Self.trimmedOrNil(firstName),
                lastName: Self.trimmedOrNil(lastName),
                homeCity: homeCity.trimmingCharacters(in: .whitespacesAndNewlines)
            ),
            filmer: FilmerProfileUpdate(
                gear: gearOptions.filter(gear.contains),
                styles: styleOptions.filter(styles.contains),
                hourlyRateCents: hourlyCents,
                parkDropInCents: parkDropInCents
            )
        )
    }

    private static func options(_ listed: [String], keeping saved: [String]) -> [String] {
        listed + saved.filter { !listed.contains($0) }
    }

    private static func trimmedOrNil(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct FilmerProfileChanges: Equatable {
    let profile: ProfileBasicsUpdate
    let filmer: FilmerProfileUpdate
}

/// What the profile screen needs from the backend. A protocol so the store
/// can be tested against a fake (FilmerProfileTests).
protocol FilmerProfileAPI: Sendable {
    /// The `profiles` row, and the `filmer_profiles` row if they have one.
    func load(filmerID: UUID) async throws -> (Profile, FilmerProfileDetails?)
    /// Uploads to `avatars` and returns the object path.
    func uploadAvatar(_ jpeg: Data, for userID: UUID) async throws -> String
    func updateProfile(_ update: ProfileBasicsUpdate, for userID: UUID) async throws
    func updateFilmer(_ update: FilmerProfileUpdate, for userID: UUID) async throws
}

@MainActor
@Observable
final class FilmerProfileStore {
    enum State: Equatable {
        case loading
        case loaded(FilmerPublicProfile)
        /// They have no `filmer_profiles` row, so there's no filmer profile.
        case notAFilmer
        case failed(message: String)
    }

    private(set) var state: State = .loading
    private(set) var isSaving = false
    private(set) var saveErrorMessage: String?

    private let api: FilmerProfileAPI

    init(api: FilmerProfileAPI = FilmerProfileRepository()) {
        self.api = api
    }

    func load(filmerID: UUID) async {
        do {
            let (profile, details) = try await api.load(filmerID: filmerID)
            state = details.map { .loaded(FilmerPublicProfile(profile: profile, details: $0)) } ?? .notAFilmer
        } catch {
            state = .failed(message: error.edgeFunctionUserMessage)
        }
    }

    func clearSaveError() { saveErrorMessage = nil }

    /// Returns whether everything saved, so the form knows to close. The
    /// photo goes first: its path is part of the `profiles` update.
    func save(_ draft: FilmerProfileEditDraft, filmerID: UUID, avatarJPEG: Data?) async -> Bool {
        guard let changes = draft.changes else {
            saveErrorMessage = draft.validationMessage
            return false
        }
        isSaving = true
        saveErrorMessage = nil
        defer { isSaving = false }
        do {
            var profileUpdate = changes.profile
            if let avatarJPEG {
                profileUpdate.avatarURL = try await api.uploadAvatar(avatarJPEG, for: filmerID)
            }
            try await api.updateProfile(profileUpdate, for: filmerID)
            try await api.updateFilmer(changes.filmer, for: filmerID)
        } catch {
            saveErrorMessage = error.edgeFunctionUserMessage
            return false
        }
        await load(filmerID: filmerID)
        return true
    }
}
