import XCTest
@testable import SpotCheck

/// A filmer's work, read from posted clips (`20261129120000_clips.sql`):
/// the tags on a spot's details (Alex, 2026-11-29: "If a video was posted by
/// a filmer with the spots address, then display the filmers tag on the spots
/// details"), their WORKS AT spots, and the PORTFOLIO they choose.
@MainActor
final class FilmerWorkTests: XCTestCase {

    private let filmerID = UUID()
    private let clipA = UUID()
    private let clipB = UUID()
    private let clipC = UUID()

    // MARK: - One name rule everywhere

    func testANameIsTheFullNameOrTheUsername() {
        XCTAssertEqual(PersonName.display(firstName: " Rider ", lastName: "Okafor", username: "r"), "Rider Okafor")
        XCTAssertEqual(PersonName.display(firstName: nil, lastName: "Okafor", username: "r"), "Okafor")
        XCTAssertEqual(PersonName.display(firstName: "", lastName: "  ", username: "rider.okafor"), "rider.okafor")
    }

    // MARK: - Tags on a spot

    func testASpotFilmerDecodesFromSpotFilmers() throws {
        let json = """
        [{"filmer_id":"\(filmerID.uuidString.lowercased())","username":"rider.okafor","first_name":"Rider",
          "last_name":null,"avatar_url":"a/b.jpg","clip_count":3}]
        """
        let filmers = try JSONDecoder().decode([SpotFilmer].self, from: Data(json.utf8))

        XCTAssertEqual(filmers, [SpotFilmer(
            filmerID: filmerID, username: "rider.okafor", firstName: "Rider", lastName: nil,
            avatarURL: "a/b.jpg", clipCount: 3
        )])
        XCTAssertEqual(filmers[0].displayName, "Rider")
    }

    func testATagSaysHowManyClipsTheyHaveThere() {
        XCTAssertEqual(spotFilmer(clips: 1).clipCountText, "1 clip")
        XCTAssertEqual(spotFilmer(clips: 4).clipCountText, "4 clips")
    }

    // MARK: - WORKS AT and PORTFOLIO

    func testWorksAtDecodesFromFilmerSpots() throws {
        let spotID = UUID()
        let json = #"[{"id":"\#(spotID.uuidString)","name":"Eggs","city":"Boston","clip_count":2}]"#

        let spots = try JSONDecoder().decode([FilmerSpot].self, from: Data(json.utf8))

        XCTAssertEqual(spots, [FilmerSpot(id: spotID, name: "Eggs", city: "Boston", clipCount: 2)])
    }

    /// `filmer_portfolio_clips` with its clip embedded, as PostgREST returns it.
    func testAPortfolioEntryDecodesWithItsClip() throws {
        let json = """
        [{"position":0,"clips":{"id":"\(clipA.uuidString)","video_path":"u/a.mov","caption":"Kickflip"}}]
        """

        let entries = try JSONDecoder().decode([FilmerPortfolioClip].self, from: Data(json.utf8))

        XCTAssertEqual(entries, [FilmerPortfolioClip(clipID: clipA, videoPath: "u/a.mov", caption: "Kickflip", position: 0)])
        XCTAssertEqual(entries[0].title, "Kickflip")
    }

    func testAnUncaptionedClipStillHasATitle() {
        XCTAssertEqual(FilmerPortfolioClip(clipID: clipA, videoPath: "p", caption: nil, position: 2).title, "Clip 3")
    }

    // MARK: - Choosing portfolio clips

    func testTheSelectionStartsInTheSavedOrder() {
        let selection = PortfolioSelection(saved: [clipB, clipA])

        XCTAssertEqual(selection.orderedClipIDs, [clipB, clipA])
        XCTAssertEqual(selection.displayNumber(of: clipA), 2, "shown 1-based on the clip")
        XCTAssertNil(selection.displayNumber(of: clipC))
        XCTAssertFalse(selection.hasChanges)
    }

    func testTappingAddsToTheEndAndTappingAgainRemoves() {
        var selection = PortfolioSelection(saved: [clipA])

        selection.toggle(clipC)
        selection.toggle(clipB)
        XCTAssertEqual(selection.orderedClipIDs, [clipA, clipC, clipB])

        selection.toggle(clipA)
        XCTAssertEqual(selection.orderedClipIDs, [clipC, clipB])
        XCTAssertTrue(selection.hasChanges)
    }

    func testTheRowsAreNumberedFromZeroInOrder() {
        var selection = PortfolioSelection(saved: [])
        selection.toggle(clipB)
        selection.toggle(clipA)

        XCTAssertEqual(selection.entries(filmerID: filmerID), [
            PortfolioEntry(filmerID: filmerID, clipID: clipB, position: 0),
            PortfolioEntry(filmerID: filmerID, clipID: clipA, position: 1)
        ])
    }

    func testAnEntryIsSentWithLowercaseIDs() throws {
        let body = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(PortfolioEntry(filmerID: filmerID, clipID: clipA, position: 0))
        ) as? [String: Any]

        XCTAssertEqual(body?["filmer_id"] as? String, filmerID.uuidString.lowercased())
        XCTAssertEqual(body?["clip_id"] as? String, clipA.uuidString.lowercased())
        XCTAssertEqual(body?["position"] as? Int, 0)
    }

    // MARK: - The store

    func testLoadingReadsWorksAtAndPortfolio() async {
        let api = FakeFilmerWorkAPI()
        api.spots = [FilmerSpot(id: UUID(), name: "Eggs", city: "Boston", clipCount: 2)]
        api.portfolio = [portfolioEntry(clipA, at: 0)]
        let store = FilmerWorkStore(api: api)

        await store.load(filmerID: filmerID)

        XCTAssertEqual(store.worksAt, api.spots)
        XCTAssertEqual(store.portfolio, api.portfolio)
    }

    /// The profile itself is what matters; an empty section is better than
    /// no profile.
    func testAFailedReadLeavesTheSectionsEmpty() async {
        let api = FakeFilmerWorkAPI()
        api.readError = URLError(.badServerResponse)
        let store = FilmerWorkStore(api: api)

        await store.load(filmerID: filmerID)

        XCTAssertEqual(store.worksAt, [])
        XCTAssertEqual(store.portfolio, [])
    }

    func testAnUnchangedSelectionSendsNothing() async {
        let api = FakeFilmerWorkAPI()
        let store = FilmerWorkStore(api: api)

        let saved = await store.savePortfolio(PortfolioSelection(saved: [clipA]), filmerID: filmerID)

        XCTAssertTrue(saved)
        XCTAssertEqual(api.writes, [])
    }

    /// Delete first: `(filmer_id, position)` is unique, so the new numbering
    /// can't go in while the old rows hold the positions.
    func testSavingReplacesThePortfolioThenRereadsIt() async {
        let api = FakeFilmerWorkAPI()
        let store = FilmerWorkStore(api: api)
        var selection = PortfolioSelection(saved: [clipA])
        selection.toggle(clipB)
        api.portfolio = [portfolioEntry(clipA, at: 0), portfolioEntry(clipB, at: 1)]

        let saved = await store.savePortfolio(selection, filmerID: filmerID)

        XCTAssertTrue(saved)
        XCTAssertEqual(api.writes, ["delete", "insert"])
        XCTAssertEqual(api.inserted.last, selection.entries(filmerID: filmerID))
        XCTAssertEqual(store.portfolio, api.portfolio)
    }

    func testAFailedInsertPutsTheOldPortfolioBack() async {
        let api = FakeFilmerWorkAPI()
        api.insertErrors = [URLError(.badServerResponse)]
        let store = FilmerWorkStore(api: api)
        var selection = PortfolioSelection(saved: [clipA, clipB])
        selection.toggle(clipC)

        let saved = await store.savePortfolio(selection, filmerID: filmerID)

        XCTAssertFalse(saved)
        XCTAssertEqual(api.writes, ["delete", "insert", "insert"])
        XCTAssertEqual(api.inserted.last, PortfolioSelection(saved: [clipA, clipB]).entries(filmerID: filmerID))
        XCTAssertEqual(store.portfolioErrorMessage, EdgeFunctionError.genericMessage)
    }

    func testAFailedDeleteChangesNothing() async {
        let api = FakeFilmerWorkAPI()
        api.deleteError = URLError(.badServerResponse)
        let store = FilmerWorkStore(api: api)
        var selection = PortfolioSelection(saved: [clipA])
        selection.toggle(clipB)

        let saved = await store.savePortfolio(selection, filmerID: filmerID)

        XCTAssertFalse(saved)
        XCTAssertEqual(api.writes, ["delete"])
    }

    // MARK: - Fixtures

    private func spotFilmer(clips: Int) -> SpotFilmer {
        SpotFilmer(filmerID: filmerID, username: "r", firstName: nil, lastName: nil, avatarURL: nil, clipCount: clips)
    }

    private func portfolioEntry(_ id: UUID, at position: Int) -> FilmerPortfolioClip {
        FilmerPortfolioClip(clipID: id, videoPath: "p/\(id).mov", caption: nil, position: position)
    }
}

@MainActor
final class FakeFilmerWorkAPI: FilmerWorkAPI {
    var spots: [FilmerSpot] = []
    var portfolio: [FilmerPortfolioClip] = []
    var readError: Error?
    var deleteError: Error?
    /// Consumed one per insert call, in order.
    var insertErrors: [Error] = []

    private(set) var writes: [String] = []
    private(set) var inserted: [[PortfolioEntry]] = []

    func spotFilmers(spotID: UUID) async throws -> [SpotFilmer] { [] }

    func worksAt(filmerID: UUID) async throws -> [FilmerSpot] {
        if let readError { throw readError }
        return spots
    }

    func portfolio(filmerID: UUID) async throws -> [FilmerPortfolioClip] {
        if let readError { throw readError }
        return portfolio
    }

    func creditedPublicClips(filmerID: UUID) async throws -> [CreditedClip] { [] }

    func deletePortfolio(filmerID: UUID) async throws {
        writes.append("delete")
        if let deleteError { throw deleteError }
    }

    func insertPortfolio(_ entries: [PortfolioEntry]) async throws {
        writes.append("insert")
        if !insertErrors.isEmpty { throw insertErrors.removeFirst() }
        inserted.append(entries)
    }
}
