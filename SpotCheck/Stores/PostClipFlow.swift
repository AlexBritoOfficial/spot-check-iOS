import Foundation
import Observation

/// What Post Clip has picked so far.
struct PostClipDraft: Equatable {
    struct TaggedSpot: Equatable, Identifiable {
        let id: UUID
        let name: String
    }

    let posterID: UUID
    var video: ClipVideo?
    var caption = ""
    var spot: TaggedSpot?
    var visibility: ClipVisibility = .public
    var creditedFilmer: CreditedFilmer?

    /// A filmer posting is credited by default: it's their own footage, and
    /// the credit is what links viewers to book them. A skater picks who
    /// filmed it, or leaves it blank.
    init(posterID: UUID, posterIsFilmer: Bool, posterName: String = "", posterAvatarURL: String? = nil) {
        self.posterID = posterID
        if posterIsFilmer {
            creditedFilmer = CreditedFilmer(id: posterID, name: posterName, avatarURL: posterAvatarURL)
        }
    }

    var canPost: Bool { video != nil }

    func newClip(id: UUID, videoPath: String) -> NewClip? {
        guard canPost else { return nil }
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return NewClip(
            id: id,
            posterID: posterID,
            creditedFilmerID: creditedFilmer?.id,
            spotID: spot?.id,
            videoPath: videoPath,
            caption: trimmedCaption.isEmpty ? nil : trimmedCaption,
            visibility: visibility
        )
    }
}

/// What posting needs from the device and the backend. A protocol so the
/// flow can be tested against a fake (PostClipTests).
protocol PostClipAPI: Sendable {
    /// A copy of the video with location and other personal metadata removed.
    func strippedCopy(of video: ClipVideo) async throws -> ClipVideo
    func upload(_ video: ClipVideo, to path: String) async throws
    func insert(_ clip: NewClip) async throws
    /// Best effort: cleans up a video whose row couldn't be saved.
    func removeVideo(at path: String) async
}

@MainActor
@Observable
final class PostClipFlow {
    static let unreadableVideoMessage = "That video couldn't be read. Try another one."

    private(set) var isPosting = false
    private(set) var errorMessage: String?

    private let api: PostClipAPI
    private let makeClipID: () -> UUID

    init(api: PostClipAPI = ClipsRepository(), makeClipID: @escaping () -> UUID = UUID.init) {
        self.api = api
        self.makeClipID = makeClipID
    }

    /// Returns whether the clip was posted, so the screen knows to close.
    /// Order matters: the video is cleaned before anything leaves the phone,
    /// and uploaded before the row, because the row is what makes it
    /// readable (`can_read_clip_video`). A row that fails to save takes its
    /// upload with it.
    func post(_ draft: PostClipDraft) async -> Bool {
        guard let video = draft.video, !isPosting else { return false }
        isPosting = true
        errorMessage = nil
        defer { isPosting = false }

        let cleaned: ClipVideo
        do {
            cleaned = try await api.strippedCopy(of: video)
        } catch {
            errorMessage = Self.unreadableVideoMessage
            return false
        }
        // The cleaned copy is a temporary file; it's done with once uploaded.
        defer {
            if cleaned.fileURL != video.fileURL { try? FileManager.default.removeItem(at: cleaned.fileURL) }
        }

        let clipID = makeClipID()
        let path = StorageObjectPath.clip(posterID: draft.posterID, clipID: clipID, fileExtension: cleaned.format.fileExtension)
        guard let clip = draft.newClip(id: clipID, videoPath: path) else { return false }

        do {
            try await api.upload(cleaned, to: path)
        } catch {
            errorMessage = error.edgeFunctionUserMessage
            return false
        }
        do {
            try await api.insert(clip)
        } catch {
            await api.removeVideo(at: path)
            errorMessage = error.edgeFunctionUserMessage
            return false
        }
        return true
    }
}
