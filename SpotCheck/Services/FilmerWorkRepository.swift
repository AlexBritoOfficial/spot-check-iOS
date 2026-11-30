import Foundation
import Supabase

/// Reads a filmer's work from posted clips and writes the signed-in filmer's
/// portfolio (`20261129120000_clips.sql`). The two reads are security-invoker
/// functions, so a private spot never shows up for someone who can't see it,
/// and the portfolio policies only let a filmer add public clips they're
/// credited on.
struct FilmerWorkRepository: FilmerWorkAPI {
    var client: SupabaseClient = SupabaseClientProvider.shared

    func spotFilmers(spotID: UUID) async throws -> [SpotFilmer] {
        try await client
            .rpc("spot_filmers", params: ["p_spot_id": spotID.uuidString.lowercased()])
            .execute()
            .value
    }

    func worksAt(filmerID: UUID) async throws -> [FilmerSpot] {
        try await client
            .rpc("filmer_spots", params: ["p_filmer_id": filmerID.uuidString.lowercased()])
            .execute()
            .value
    }

    func portfolio(filmerID: UUID) async throws -> [FilmerPortfolioClip] {
        try await client
            .from("filmer_portfolio_clips")
            .select(FilmerPortfolioClip.columns)
            .eq("filmer_id", value: filmerID)
            .order("position")
            .execute()
            .value
    }

    func creditedPublicClips(filmerID: UUID) async throws -> [CreditedClip] {
        try await client
            .from("clips")
            .select(CreditedClip.columns)
            .eq("credited_filmer_id", value: filmerID)
            .eq("visibility", value: ClipVisibility.public.rawValue)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    func deletePortfolio(filmerID: UUID) async throws {
        try await client
            .from("filmer_portfolio_clips")
            .delete()
            .eq("filmer_id", value: filmerID)
            .execute()
    }

    func insertPortfolio(_ entries: [PortfolioEntry]) async throws {
        guard !entries.isEmpty else { return }
        try await client.from("filmer_portfolio_clips").insert(entries).execute()
    }
}
