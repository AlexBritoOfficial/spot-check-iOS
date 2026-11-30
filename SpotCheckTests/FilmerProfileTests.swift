import XCTest
@testable import SpotCheck

/// ProProfileScreen with a real filmer behind it: what a skater sees before
/// booking (Alex, 2026-11-29: "A skater looking to book a session w/ a filmer
/// should see filmers ProProfileScreen before they book"), and what the filmer
/// can change on their own profile ("in order to make profile edit changes").
@MainActor
final class FilmerProfileTests: XCTestCase {

    private let filmerID = UUID()
    private let skaterID = UUID()

    // MARK: - What the profile shows

    func testTheNameIsTheFilmersFullNameWhenTheyGaveOne() {
        let profile = filmerProfile(firstName: "Rider", lastName: "Okafor")

        XCTAssertEqual(profile.displayName, "Rider Okafor")
        XCTAssertEqual(profile.initial, "R")
    }

    func testTheNameFallsBackToTheUsername() {
        let profile = filmerProfile(firstName: nil, lastName: "  ")

        XCTAssertEqual(profile.displayName, "rider.okafor")
        XCTAssertEqual(profile.initial, "R")
    }

    func testTheSubtitleIsTheHandleAndCity() {
        XCTAssertEqual(filmerProfile(homeCity: "Boston").subtitle, "@rider.okafor · Boston")
        XCTAssertEqual(filmerProfile(homeCity: "").subtitle, "@rider.okafor")
    }

    func testTheStartingPriceIsTheCheaperOfTheTwoRates() {
        XCTAssertEqual(filmerProfile(hourly: 6000, parkDropIn: 4000).startingPriceText, "from $40")
        XCTAssertEqual(filmerProfile(hourly: 6050, parkDropIn: nil).startingPriceText, "from $60.50")
        XCTAssertNil(filmerProfile(hourly: nil, parkDropIn: nil).startingPriceText)
    }

    func testTheBackgroundCheckBadgeOnlyShowsOnceItPassed() {
        XCTAssertTrue(filmerProfile(backgroundCheck: .passed).isBackgroundChecked)
        XCTAssertFalse(filmerProfile(backgroundCheck: .inReview).isBackgroundChecked)
    }

    // MARK: - Who sees which button

    func testASkaterCanRequestASessionNamedForTheFilmer() {
        let action = filmerProfile(firstName: "Rider", lastName: "Okafor").primaryAction(viewerID: skaterID)

        XCTAssertEqual(action, .requestSession(FilmBookingScreen.RequestedFilmer(id: filmerID, name: "Rider Okafor")))
    }

    func testTheFilmerSeesEditInsteadOfRequest() {
        XCTAssertEqual(filmerProfile().primaryAction(viewerID: filmerID), .editProfile)
    }

    func testTheFilmerCanEditEvenWhilePaused() {
        XCTAssertEqual(filmerProfile(pausedAt: .now).primaryAction(viewerID: filmerID), .editProfile)
    }

    /// `filmer_go_live()` hasn't run, or strikes paused them: a request named
    /// for them could never be accepted.
    func testAFilmerWhoIsNotLiveOrIsPausedCannotBeRequested() {
        XCTAssertEqual(filmerProfile(wentLiveAt: nil).primaryAction(viewerID: skaterID), .notTakingRequests)
        XCTAssertEqual(filmerProfile(pausedAt: .now).primaryAction(viewerID: skaterID), .notTakingRequests)
    }

    // MARK: - Editing

    func testTheEditFormStartsFromWhatIsSaved() {
        let draft = FilmerProfileEditDraft(profile: filmerProfile(hourly: 6050, parkDropIn: 4000))

        XCTAssertEqual(draft.firstName, "Rider")
        XCTAssertEqual(draft.homeCity, "Boston")
        XCTAssertEqual(draft.gear, ["VX1000 / tapeless"])
        XCTAssertEqual(draft.styles, ["Street follow-lines"])
        XCTAssertEqual(draft.hourlyRateText, "60.50")
        XCTAssertEqual(draft.parkDropInText, "40")
    }

    func testDollarAmountsBecomeCents() {
        XCTAssertEqual(DollarAmount.cents(from: "60"), .valid(6000))
        XCTAssertEqual(DollarAmount.cents(from: " $60.5 "), .valid(6050))
        XCTAssertEqual(DollarAmount.cents(from: "1,200"), .valid(120_000))
        XCTAssertEqual(DollarAmount.cents(from: ""), .empty)
        XCTAssertEqual(DollarAmount.cents(from: "abc"), .invalid)
        XCTAssertEqual(DollarAmount.cents(from: "-5"), .invalid)
        XCTAssertEqual(DollarAmount.cents(from: "0"), .invalid)
        XCTAssertEqual(DollarAmount.cents(from: "60.555"), .invalid)
    }

    /// `filmer_go_live()` refuses anyone without an hourly rate, and named
    /// requests are priced from it, so it can't be cleared.
    func testAnHourlyRateIsRequired() {
        var draft = FilmerProfileEditDraft(profile: filmerProfile())
        draft.hourlyRateText = ""

        XCTAssertEqual(draft.validationMessage, "Set an hourly rate so skaters can book you.")
        XCTAssertNil(draft.changes)
    }

    func testAParkDropInRateIsOptional() {
        var draft = FilmerProfileEditDraft(profile: filmerProfile())
        draft.parkDropInText = ""

        XCTAssertNil(draft.validationMessage)
        XCTAssertNil(draft.changes?.filmer.parkDropInCents)
    }

    func testAPriceThatIsNotDollarsIsRefused() {
        var draft = FilmerProfileEditDraft(profile: filmerProfile())
        draft.parkDropInText = "forty"

        XCTAssertEqual(draft.validationMessage, "Enter prices in dollars, like 60 or 60.50.")
        XCTAssertNil(draft.changes)
    }

    func testTheChangesCarryEveryEditableField() throws {
        var draft = FilmerProfileEditDraft(profile: filmerProfile())
        draft.firstName = "  Rider "
        draft.lastName = ""
        draft.homeCity = "Somerville"
        draft.gear = ["Long lens (telephoto)", "VX1000 / tapeless"]
        draft.styles = []
        draft.hourlyRateText = "75"
        draft.parkDropInText = "45"

        let changes = try XCTUnwrap(draft.changes)

        XCTAssertEqual(changes.profile, ProfileBasicsUpdate(firstName: "Rider", lastName: nil, homeCity: "Somerville"))
        // Saved in the same order the application screen lists them.
        XCTAssertEqual(changes.filmer.gear, ["VX1000 / tapeless", "Long lens (telephoto)"])
        XCTAssertEqual(changes.filmer.styles, [])
        XCTAssertEqual(changes.filmer.hourlyRateCents, 7500)
        XCTAssertEqual(changes.filmer.parkDropInCents, 4500)
    }

    /// Something saved before the option list changed stays selectable, so
    /// opening the form and saving never silently drops it.
    func testGearNotInTheOptionListIsKept() throws {
        let draft = FilmerProfileEditDraft(profile: filmerProfile(gear: ["Gimbal", "VX1000 / tapeless"]))

        XCTAssertEqual(draft.gearOptions.last, "Gimbal")
        XCTAssertEqual(try XCTUnwrap(draft.changes).filmer.gear, ["VX1000 / tapeless", "Gimbal"])
    }

    /// A save without a new photo must not send `avatar_url` at all, or it
    /// would wipe the photo they already have.
    func testSavingWithoutANewPhotoLeavesTheAvatarAlone() throws {
        let body = try encodedKeys(ProfileBasicsUpdate(firstName: "Rider", lastName: nil, homeCity: "Boston"))

        XCTAssertFalse(body.keys.contains("avatar_url"))
        XCTAssertTrue(body["last_name"] is NSNull, "a cleared last name is saved as null")
    }

    func testAClearedParkDropInRateIsSavedAsNull() throws {
        let update = FilmerProfileUpdate(gear: [], styles: [], hourlyRateCents: 6000, parkDropInCents: nil)

        let body = try encodedKeys(update)

        XCTAssertTrue(body["park_drop_in_cents"] is NSNull)
        XCTAssertEqual(body["hourly_rate_cents"] as? Int, 6000)
    }

    // MARK: - The store

    func testLoadingReadsTheProfileAndTheFilmerRow() async {
        let api = FakeFilmerProfileAPI()
        api.profile = profile()
        api.details = details()
        let store = FilmerProfileStore(api: api)

        await store.load(filmerID: filmerID)

        XCTAssertEqual(store.state, .loaded(filmerProfile()))
    }

    func testSomeoneWithNoFilmerRowIsNotShownAsAFilmer() async {
        let api = FakeFilmerProfileAPI()
        api.profile = profile()
        api.details = nil
        let store = FilmerProfileStore(api: api)

        await store.load(filmerID: filmerID)

        XCTAssertEqual(store.state, .notAFilmer)
    }

    func testALoadFailureShowsAUserMessage() async {
        let api = FakeFilmerProfileAPI()
        api.loadError = URLError(.badServerResponse)
        let store = FilmerProfileStore(api: api)

        await store.load(filmerID: filmerID)

        XCTAssertEqual(store.state, .failed(message: EdgeFunctionError.genericMessage))
    }

    func testSavingWritesBothRowsThenReloads() async throws {
        let api = FakeFilmerProfileAPI()
        api.profile = profile()
        api.details = details()
        let store = FilmerProfileStore(api: api)
        await store.load(filmerID: filmerID)
        var draft = FilmerProfileEditDraft(profile: filmerProfile())
        draft.hourlyRateText = "75"
        api.detailsAfterSave = details(hourly: 7500)

        let saved = await store.save(draft, filmerID: filmerID, avatarJPEG: nil)

        XCTAssertTrue(saved)
        XCTAssertEqual(api.calls, ["load", "updateProfile", "updateFilmer", "load"])
        XCTAssertEqual(api.filmerUpdates.last?.hourlyRateCents, 7500)
        XCTAssertEqual(store.state, .loaded(filmerProfile(hourly: 7500)))
    }

    func testANewPhotoIsUploadedAndItsPathSaved() async {
        let api = FakeFilmerProfileAPI()
        api.profile = profile()
        api.details = details()
        api.uploadedAvatarPath = "abc/photo.jpg"
        let store = FilmerProfileStore(api: api)

        _ = await store.save(FilmerProfileEditDraft(profile: filmerProfile()), filmerID: filmerID, avatarJPEG: Data([1, 2]))

        XCTAssertEqual(api.calls.prefix(2), ["uploadAvatar", "updateProfile"])
        XCTAssertEqual(api.profileUpdates.last?.avatarURL, "abc/photo.jpg")
    }

    func testAnInvalidFormSavesNothing() async {
        let api = FakeFilmerProfileAPI()
        let store = FilmerProfileStore(api: api)
        var draft = FilmerProfileEditDraft(profile: filmerProfile())
        draft.hourlyRateText = ""

        let saved = await store.save(draft, filmerID: filmerID, avatarJPEG: nil)

        XCTAssertFalse(saved)
        XCTAssertEqual(api.calls, [])
        XCTAssertEqual(store.saveErrorMessage, "Set an hourly rate so skaters can book you.")
    }

    func testAFailedSaveKeepsTheFormOpenWithAMessage() async {
        let api = FakeFilmerProfileAPI()
        api.updateError = URLError(.badServerResponse)
        let store = FilmerProfileStore(api: api)

        let saved = await store.save(FilmerProfileEditDraft(profile: filmerProfile()), filmerID: filmerID, avatarJPEG: nil)

        XCTAssertFalse(saved)
        XCTAssertEqual(store.saveErrorMessage, EdgeFunctionError.genericMessage)
        XCTAssertFalse(store.isSaving)
    }

    // MARK: - Fixtures

    private func encodedKeys(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func profile(
        firstName: String? = "Rider",
        lastName: String? = "Okafor",
        homeCity: String = "Boston"
    ) -> Profile {
        Profile(
            id: filmerID, username: "rider.okafor", homeCity: homeCity,
            firstName: firstName, lastName: lastName, stance: nil, discipline: nil,
            avatarURL: nil, age: nil, yearsSkating: nil, filmer: true,
            createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    private func details(
        gear: [String] = ["VX1000 / tapeless"],
        hourly: Int? = 6000,
        parkDropIn: Int? = 4000,
        backgroundCheck: ReviewStatus = .passed,
        wentLiveAt: Date? = Date(timeIntervalSince1970: 100),
        pausedAt: Date? = nil
    ) -> FilmerProfileDetails {
        FilmerProfileDetails(
            gear: gear, styles: ["Street follow-lines"],
            hourlyRateCents: hourly, parkDropInCents: parkDropIn,
            backgroundCheckStatus: backgroundCheck, wentLiveAt: wentLiveAt, pausedAt: pausedAt
        )
    }

    private func filmerProfile(
        firstName: String? = "Rider",
        lastName: String? = "Okafor",
        homeCity: String = "Boston",
        gear: [String] = ["VX1000 / tapeless"],
        hourly: Int? = 6000,
        parkDropIn: Int? = 4000,
        backgroundCheck: ReviewStatus = .passed,
        wentLiveAt: Date? = Date(timeIntervalSince1970: 100),
        pausedAt: Date? = nil
    ) -> FilmerPublicProfile {
        FilmerPublicProfile(
            profile: profile(firstName: firstName, lastName: lastName, homeCity: homeCity),
            details: details(
                gear: gear, hourly: hourly, parkDropIn: parkDropIn,
                backgroundCheck: backgroundCheck, wentLiveAt: wentLiveAt, pausedAt: pausedAt
            )
        )
    }
}

@MainActor
final class FakeFilmerProfileAPI: FilmerProfileAPI {
    var profile: Profile?
    var details: FilmerProfileDetails?
    var detailsAfterSave: FilmerProfileDetails?
    var uploadedAvatarPath = "avatar.jpg"
    var loadError: Error?
    var updateError: Error?

    private(set) var calls: [String] = []
    private(set) var profileUpdates: [ProfileBasicsUpdate] = []
    private(set) var filmerUpdates: [FilmerProfileUpdate] = []

    func load(filmerID: UUID) async throws -> (Profile, FilmerProfileDetails?) {
        calls.append("load")
        if let loadError { throw loadError }
        guard let profile else { throw URLError(.badServerResponse) }
        return (profile, details)
    }

    func uploadAvatar(_ jpeg: Data, for userID: UUID) async throws -> String {
        calls.append("uploadAvatar")
        return uploadedAvatarPath
    }

    func updateProfile(_ update: ProfileBasicsUpdate, for userID: UUID) async throws {
        calls.append("updateProfile")
        if let updateError { throw updateError }
        profileUpdates.append(update)
    }

    func updateFilmer(_ update: FilmerProfileUpdate, for userID: UUID) async throws {
        calls.append("updateFilmer")
        if let updateError { throw updateError }
        filmerUpdates.append(update)
        if let detailsAfterSave { details = detailsAfterSave }
    }
}
