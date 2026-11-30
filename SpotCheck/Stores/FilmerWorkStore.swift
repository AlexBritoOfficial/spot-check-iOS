import Foundation
import Observation

/// What a filmer's work needs from the backend. A protocol so the store can
/// be tested against a fake (FilmerWorkTests).
protocol FilmerWorkAPI: Sendable {
    func spotFilmers(spotID: UUID) async throws -> [SpotFilmer]
    func worksAt(filmerID: UUID) async throws -> [FilmerSpot]
    func portfolio(filmerID: UUID) async throws -> [FilmerPortfolioClip]
    func creditedPublicClips(filmerID: UUID) async throws -> [CreditedClip]
    func deletePortfolio(filmerID: UUID) async throws
    func insertPortfolio(_ entries: [PortfolioEntry]) async throws
}

/// ProProfileScreen's WORKS AT and PORTFOLIO, and the portfolio choice in
/// EditFilmerProfileScreen.
@MainActor
@Observable
final class FilmerWorkStore {
    private(set) var worksAt: [FilmerSpot] = []
    private(set) var portfolio: [FilmerPortfolioClip] = []
    private(set) var creditedClips: [CreditedClip] = []
    private(set) var portfolioErrorMessage: String?

    private let api: FilmerWorkAPI

    init(api: FilmerWorkAPI = FilmerWorkRepository()) {
        self.api = api
    }

    /// Best effort: a section that can't be read stays empty rather than
    /// taking the profile down with it.
    func load(filmerID: UUID) async {
        async let spots = try? api.worksAt(filmerID: filmerID)
        async let clips = try? api.portfolio(filmerID: filmerID)
        worksAt = await spots ?? []
        portfolio = await clips ?? []
    }

    func loadCreditedClips(filmerID: UUID) async {
        creditedClips = (try? await api.creditedPublicClips(filmerID: filmerID)) ?? []
    }

    /// Returns whether the portfolio now matches the selection.
    ///
    /// Replaces it in two steps, delete then insert, because
    /// `(filmer_id, position)` is unique and the old rows hold the positions
    /// the new numbering needs. An upsert can't do it: it would also write
    /// `filmer_id` and `clip_id`, and only `position` is updatable. If the
    /// insert fails, the saved portfolio is put back, so a failed save never
    /// leaves it empty.
    func savePortfolio(_ selection: PortfolioSelection, filmerID: UUID) async -> Bool {
        guard selection.hasChanges else { return true }
        portfolioErrorMessage = nil
        do {
            try await api.deletePortfolio(filmerID: filmerID)
        } catch {
            portfolioErrorMessage = error.edgeFunctionUserMessage
            return false
        }
        do {
            try await api.insertPortfolio(selection.entries(filmerID: filmerID))
        } catch {
            try? await api.insertPortfolio(selection.savedSelection.entries(filmerID: filmerID))
            portfolioErrorMessage = error.edgeFunctionUserMessage
            return false
        }
        portfolio = (try? await api.portfolio(filmerID: filmerID)) ?? portfolio
        return true
    }
}
