import Foundation
import Supabase

/// Posts clips: the video goes to the private `clips` bucket under the
/// poster's own folder, then the row goes into `public.clips`, whose RLS
/// and triggers check the poster, the credit and the spot
/// (`20261129120000_clips.sql`).
struct ClipsRepository: PostClipAPI {
    var client: SupabaseClient = SupabaseClientProvider.shared
    private static let bucket = "clips"

    func strippedCopy(of video: ClipVideo) async throws -> ClipVideo {
        try await ClipMetadataStripper.strippedCopy(of: video)
    }

    func upload(_ video: ClipVideo, to path: String) async throws {
        try await client.storage.from(Self.bucket).upload(
            path,
            fileURL: video.fileURL,
            options: FileOptions(contentType: video.format.contentType)
        )
    }

    func insert(_ clip: NewClip) async throws {
        try await client.from("clips").insert(clip).execute()
    }

    func removeVideo(at path: String) async {
        _ = try? await client.storage.from(Self.bucket).remove(paths: [path])
    }
}
