import Foundation

/// How a person's name is shown: their full name, or their username when
/// they gave none. One rule for profiles, credits and spot tags.
enum PersonName {
    static func display(firstName: String?, lastName: String?, username: String) -> String {
        let fullName = [firstName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return fullName.isEmpty ? username : fullName
    }
}

/// One row of `spot_filmers(spot_id)`: a live filmer credited on public clips
/// at the spot, shown as a tag on its details.
struct SpotFilmer: Decodable, Equatable, Identifiable, Sendable {
    let filmerID: UUID
    let username: String
    let firstName: String?
    let lastName: String?
    let avatarURL: String?
    let clipCount: Int

    var id: UUID { filmerID }

    var displayName: String {
        PersonName.display(firstName: firstName, lastName: lastName, username: username)
    }

    var clipCountText: String { clipCount == 1 ? "1 clip" : "\(clipCount) clips" }

    enum CodingKeys: String, CodingKey {
        case filmerID = "filmer_id"
        case username
        case firstName = "first_name"
        case lastName = "last_name"
        case avatarURL = "avatar_url"
        case clipCount = "clip_count"
    }
}

/// One row of `filmer_spots(filmer_id)`: a spot in the filmer's WORKS AT.
struct FilmerSpot: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let city: String
    let clipCount: Int

    enum CodingKeys: String, CodingKey {
        case id, name, city
        case clipCount = "clip_count"
    }
}

/// A clip in a filmer's PORTFOLIO, from `filmer_portfolio_clips` with its
/// clip embedded.
struct FilmerPortfolioClip: Decodable, Equatable, Identifiable, Sendable {
    let clipID: UUID
    let videoPath: String
    let caption: String?
    let position: Int

    var id: UUID { clipID }

    /// The caption, or "Clip 3" by its place when there isn't one.
    var title: String {
        let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Clip \(position + 1)" : trimmed
    }

    init(clipID: UUID, videoPath: String, caption: String?, position: Int) {
        self.clipID = clipID
        self.videoPath = videoPath
        self.caption = caption
        self.position = position
    }

    static let columns = "position,clips(id,video_path,caption)"

    private enum CodingKeys: String, CodingKey {
        case position
        case clip = "clips"
    }

    private struct EmbeddedClip: Decodable {
        let id: UUID
        let videoPath: String
        let caption: String?

        enum CodingKeys: String, CodingKey {
            case id
            case videoPath = "video_path"
            case caption
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let clip = try container.decode(EmbeddedClip.self, forKey: .clip)
        self.init(
            clipID: clip.id,
            videoPath: clip.videoPath,
            caption: clip.caption,
            position: try container.decode(Int.self, forKey: .position)
        )
    }
}

/// A public clip the filmer is credited on: what they can choose from for
/// their portfolio.
struct CreditedClip: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let videoPath: String
    let caption: String?
    let createdAt: Date

    static let columns = "id,video_path,caption,created_at"

    enum CodingKeys: String, CodingKey {
        case id
        case videoPath = "video_path"
        case caption
        case createdAt = "created_at"
    }
}

/// A row of `filmer_portfolio_clips` as written.
struct PortfolioEntry: Encodable, Equatable, Sendable {
    let filmerID: UUID
    let clipID: UUID
    let position: Int

    enum CodingKeys: String, CodingKey {
        case filmerID = "filmer_id"
        case clipID = "clip_id"
        case position
    }

    // Lowercase, the way Postgres prints ids.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(filmerID.uuidString.lowercased(), forKey: .filmerID)
        try container.encode(clipID.uuidString.lowercased(), forKey: .clipID)
        try container.encode(position, forKey: .position)
    }
}

/// The filmer's portfolio choice while editing: an ordered list of clips,
/// where tapping a clip adds it to the end or takes it out.
struct PortfolioSelection: Equatable {
    private let saved: [UUID]
    private(set) var orderedClipIDs: [UUID]

    init(saved: [UUID]) {
        self.saved = saved
        orderedClipIDs = saved
    }

    var hasChanges: Bool { orderedClipIDs != saved }

    func contains(_ clipID: UUID) -> Bool { orderedClipIDs.contains(clipID) }

    /// 1-based, as the number shown on a chosen clip.
    func displayNumber(of clipID: UUID) -> Int? {
        orderedClipIDs.firstIndex(of: clipID).map { $0 + 1 }
    }

    mutating func toggle(_ clipID: UUID) {
        if let index = orderedClipIDs.firstIndex(of: clipID) {
            orderedClipIDs.remove(at: index)
        } else {
            orderedClipIDs.append(clipID)
        }
    }

    func entries(filmerID: UUID) -> [PortfolioEntry] {
        orderedClipIDs.enumerated().map { position, clipID in
            PortfolioEntry(filmerID: filmerID, clipID: clipID, position: position)
        }
    }

    /// What was saved before editing, to put back if a save fails halfway.
    var savedSelection: PortfolioSelection { PortfolioSelection(saved: saved) }
}
