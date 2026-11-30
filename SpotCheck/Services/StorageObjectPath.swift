import Foundation

/// Where each upload lives in Supabase Storage.
///
/// Every bucket's write policy checks that an object's first folder equals
/// `auth.uid()::text` (`20261118155808_storage.sql`,
/// `20261124120005_filmer_portfolio_storage.sql`). Postgres prints a uuid
/// lowercase and Swift's `uuidString` is uppercase, so every id in a path
/// is lowercased here, or the upload is refused.
enum StorageObjectPath {
    static func ownerFolder(for userID: UUID) -> String {
        pathComponent(userID)
    }

    /// `{user_id}/{photo_id}.jpg` in the `avatars` bucket.
    static func avatar(userID: UUID, photoID: UUID = UUID()) -> String {
        "\(ownerFolder(for: userID))/\(pathComponent(photoID)).jpg"
    }

    /// `{owner_id}/{spot_id}/{photo_id}.jpg` in the `spot-photos` bucket.
    /// Reads are gated by the spot in the second folder, which the policy
    /// casts to uuid, so its case would not matter; it is lowercased anyway
    /// so a path reads the same as the ids in the database.
    static func spotPhoto(ownerID: UUID, spotID: UUID, photoID: UUID = UUID()) -> String {
        "\(ownerFolder(for: ownerID))/\(pathComponent(spotID))/\(pathComponent(photoID)).jpg"
    }

    /// `{poster_id}/{clip_id}.{ext}` in the `clips` bucket. The clip row's
    /// own check (`clips_video_path_under_poster_prefix`) also requires the
    /// first folder to be the poster's id as Postgres prints it.
    static func clip(posterID: UUID, clipID: UUID, fileExtension: String) -> String {
        "\(ownerFolder(for: posterID))/\(pathComponent(clipID)).\(fileExtension.lowercased())"
    }

    private static func pathComponent(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }
}
