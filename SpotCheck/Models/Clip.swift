import Foundation

/// Mirrors `public.clip_visibility`.
enum ClipVisibility: String, Codable, Sendable {
    case `public`
    case `private`
}

/// The three video types the `clips` bucket accepts.
enum ClipVideoFormat: String, Equatable, Sendable {
    case quickTime = "mov"
    case mp4
    case m4v

    init?(fileExtension: String) {
        self.init(rawValue: fileExtension.lowercased())
    }

    var fileExtension: String { rawValue }

    var contentType: String {
        switch self {
        case .quickTime: "video/quicktime"
        case .mp4: "video/mp4"
        case .m4v: "video/x-m4v"
        }
    }
}

/// A video file on the device, ready to post.
struct ClipVideo: Equatable, Sendable {
    let fileURL: URL
    let format: ClipVideoFormat
}

/// The filmer a clip links viewers to, so they can book them.
struct CreditedFilmer: Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let avatarURL: String?
}

/// The row Post Clip inserts into `public.clips`. The id is made on the
/// device so the video can be uploaded under it before the row exists.
struct NewClip: Encodable, Equatable, Sendable {
    let id: UUID
    let posterID: UUID
    let creditedFilmerID: UUID?
    let spotID: UUID?
    let videoPath: String
    let caption: String?
    let visibility: ClipVisibility

    enum CodingKeys: String, CodingKey {
        case id
        case posterID = "poster_id"
        case creditedFilmerID = "credited_filmer_id"
        case spotID = "spot_id"
        case videoPath = "video_path"
        case caption
        case visibility
    }

    // Explicit: nil fields are sent as null rather than left out, and ids
    // go out lowercase, the way Postgres prints them, so the row reads the
    // same as its video path.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id.uuidString.lowercased(), forKey: .id)
        try container.encode(posterID.uuidString.lowercased(), forKey: .posterID)
        try container.encode(creditedFilmerID?.uuidString.lowercased(), forKey: .creditedFilmerID)
        try container.encode(spotID?.uuidString.lowercased(), forKey: .spotID)
        try container.encode(videoPath, forKey: .videoPath)
        try container.encode(caption, forKey: .caption)
        try container.encode(visibility, forKey: .visibility)
    }
}
