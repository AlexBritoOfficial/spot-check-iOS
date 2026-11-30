import Foundation
import Supabase

/// Reads any filmer's public profile and writes the signed-in filmer's own.
/// Both tables are readable by every signed-in user; writes are limited by
/// RLS and column grants to the caller's own rows and the editable columns
/// (`20261124120003_roles_rls.sql`), so nothing here can touch a review,
/// a strike or a pause.
struct FilmerProfileRepository: FilmerProfileAPI {
    var client: SupabaseClient = SupabaseClientProvider.shared

    func load(filmerID: UUID) async throws -> (Profile, FilmerProfileDetails?) {
        async let profile = ProfilesRepository(client: client).profile(id: filmerID)
        async let details: [FilmerProfileDetails] = client
            .from("filmer_profiles")
            .select(FilmerProfileDetails.columns)
            .eq("user_id", value: filmerID)
            .limit(1)
            .execute()
            .value
        return try await (profile, details.first)
    }

    func uploadAvatar(_ jpeg: Data, for userID: UUID) async throws -> String {
        try await AvatarStorage.upload(userID: userID, imageData: jpeg)
    }

    func updateProfile(_ update: ProfileBasicsUpdate, for userID: UUID) async throws {
        try await client
            .from("profiles")
            .update(update)
            .eq("id", value: userID)
            .execute()
    }

    func updateFilmer(_ update: FilmerProfileUpdate, for userID: UUID) async throws {
        try await client
            .from("filmer_profiles")
            .update(update)
            .eq("user_id", value: userID)
            .execute()
    }
}
