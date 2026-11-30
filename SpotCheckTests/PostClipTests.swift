import AVFoundation
import XCTest
@testable import SpotCheck

/// Post Clip, wired to the `clips` table and bucket (`spot-check-backend`
/// `20261129120000_clips.sql`). The clip is tied to a picked spot (Alex,
/// 2026-11-29: never GPS), and credits a filmer so viewers can book them.
@MainActor
final class PostClipTests: XCTestCase {

    private let posterID = UUID(uuidString: "AD4A9CE9-1B2C-4D3E-8F90-A1B2C3D4E5F6")!
    private let clipID = UUID(uuidString: "C0FFEE00-1234-4ABC-9DEF-0123456789AB")!
    private let spotID = UUID()
    private let filmerID = UUID()

    // MARK: - Where the video goes

    /// The table checks `split_part(video_path, '/', 1) = poster_id::text`,
    /// and storage RLS checks the same folder against `auth.uid()::text`.
    func testTheVideoPathIsUnderThePostersLowercaseID() {
        XCTAssertEqual(
            StorageObjectPath.clip(posterID: posterID, clipID: clipID, fileExtension: "MOV"),
            "ad4a9ce9-1b2c-4d3e-8f90-a1b2c3d4e5f6/c0ffee00-1234-4abc-9def-0123456789ab.mov"
        )
    }

    /// The bucket allows exactly these three types.
    func testOnlyTheBucketsVideoTypesAreAccepted() {
        XCTAssertEqual(ClipVideoFormat(fileExtension: "mov")?.contentType, "video/quicktime")
        XCTAssertEqual(ClipVideoFormat(fileExtension: "MP4")?.contentType, "video/mp4")
        XCTAssertEqual(ClipVideoFormat(fileExtension: "m4v")?.contentType, "video/x-m4v")
        XCTAssertNil(ClipVideoFormat(fileExtension: "avi"))
    }

    // MARK: - The draft

    func testNothingCanBePostedWithoutAVideo() {
        let draft = PostClipDraft(posterID: posterID, posterIsFilmer: false)

        XCTAssertFalse(draft.canPost)
        XCTAssertNil(draft.newClip(id: clipID, videoPath: "x"))
    }

    /// A filmer posting their own footage is the filmer to book.
    func testAFilmerPostingCreditsThemselvesByDefault() {
        let draft = PostClipDraft(posterID: posterID, posterIsFilmer: true)

        XCTAssertEqual(draft.creditedFilmer?.id, posterID)
    }

    func testASkaterStartsWithNobodyCredited() {
        XCTAssertNil(PostClipDraft(posterID: posterID, posterIsFilmer: false).creditedFilmer)
    }

    func testTheRowCarriesEverythingPicked() throws {
        var draft = PostClipDraft(posterID: posterID, posterIsFilmer: false)
        draft.video = ClipVideo(fileURL: URL(fileURLWithPath: "/tmp/a.mov"), format: .quickTime)
        draft.caption = "  Kickflip down the eight  "
        draft.spot = PostClipDraft.TaggedSpot(id: spotID, name: "Eggs")
        draft.visibility = .private
        draft.creditedFilmer = CreditedFilmer(id: filmerID, name: "Rider Okafor", avatarURL: nil)

        let row = try XCTUnwrap(draft.newClip(id: clipID, videoPath: "p/c.mov"))

        XCTAssertEqual(row, NewClip(
            id: clipID, posterID: posterID, creditedFilmerID: filmerID, spotID: spotID,
            videoPath: "p/c.mov", caption: "Kickflip down the eight", visibility: .private
        ))
    }

    func testABlankCaptionAndNoSpotAreSavedAsNull() throws {
        var draft = PostClipDraft(posterID: posterID, posterIsFilmer: false)
        draft.video = ClipVideo(fileURL: URL(fileURLWithPath: "/tmp/a.mp4"), format: .mp4)
        draft.caption = "   "

        let row = try XCTUnwrap(draft.newClip(id: clipID, videoPath: "p/c.mp4"))
        let body = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any]
        )

        XCTAssertTrue(body["caption"] is NSNull)
        XCTAssertTrue(body["spot_id"] is NSNull)
        XCTAssertTrue(body["credited_filmer_id"] is NSNull)
        XCTAssertEqual(body["visibility"] as? String, "public")
        XCTAssertEqual(body["poster_id"] as? String, posterID.uuidString.lowercased())
    }

    // MARK: - Posting

    func testPostingStripsThenUploadsThenSavesTheRow() async {
        let api = FakePostClipAPI()
        let flow = PostClipFlow(api: api, makeClipID: { self.clipID })

        let posted = await flow.post(readyDraft())

        XCTAssertTrue(posted)
        XCTAssertEqual(api.calls, ["strip", "upload", "insert"])
        XCTAssertEqual(api.uploadedPaths, [StorageObjectPath.clip(posterID: posterID, clipID: clipID, fileExtension: "mov")])
        XCTAssertEqual(api.inserted.first?.id, clipID)
        XCTAssertEqual(api.inserted.first?.videoPath, api.uploadedPaths.first)
    }

    func testAFailedUploadSavesNoRow() async {
        let api = FakePostClipAPI()
        api.uploadError = URLError(.badServerResponse)
        let flow = PostClipFlow(api: api, makeClipID: { self.clipID })

        let posted = await flow.post(readyDraft())

        XCTAssertFalse(posted)
        XCTAssertEqual(api.calls, ["strip", "upload"])
        XCTAssertEqual(flow.errorMessage, EdgeFunctionError.genericMessage)
        XCTAssertFalse(flow.isPosting)
    }

    /// The video would otherwise sit in storage with no clip pointing at it.
    func testAFailedSaveRemovesTheUploadedVideo() async {
        let api = FakePostClipAPI()
        api.insertError = URLError(.badServerResponse)
        let flow = PostClipFlow(api: api, makeClipID: { self.clipID })

        let posted = await flow.post(readyDraft())

        XCTAssertFalse(posted)
        XCTAssertEqual(api.calls, ["strip", "upload", "insert", "remove"])
        XCTAssertEqual(api.removedPaths, api.uploadedPaths)
    }

    func testAVideoThatCannotBeCleanedIsNotUploaded() async {
        let api = FakePostClipAPI()
        api.stripError = CocoaError(.fileReadCorruptFile)
        let flow = PostClipFlow(api: api, makeClipID: { self.clipID })

        let posted = await flow.post(readyDraft())

        XCTAssertFalse(posted)
        XCTAssertEqual(api.calls, ["strip"])
        XCTAssertEqual(flow.errorMessage, PostClipFlow.unreadableVideoMessage)
    }

    func testADraftWithoutAVideoSendsNothing() async {
        let api = FakePostClipAPI()
        let flow = PostClipFlow(api: api, makeClipID: { self.clipID })

        let posted = await flow.post(PostClipDraft(posterID: posterID, posterIsFilmer: false))

        XCTAssertFalse(posted)
        XCTAssertEqual(api.calls, [])
    }

    // MARK: - "We strip GPS and location data from every upload"

    /// Against real AVFoundation: a movie written with a location in its
    /// metadata comes out of the stripper without one, and still plays.
    func testTheUploadedCopyHasNoLocation() async throws {
        let source = try await Self.writeMovieWithLocation()
        defer { try? FileManager.default.removeItem(at: source) }
        let sourceHasLocation = try await Self.movieHasLocation(at: source)
        XCTAssertTrue(sourceHasLocation, "the fixture must start with a location")

        let cleaned = try await ClipMetadataStripper.strippedCopy(of: ClipVideo(fileURL: source, format: .quickTime))
        defer { try? FileManager.default.removeItem(at: cleaned.fileURL) }

        let cleanedHasLocation = try await Self.movieHasLocation(at: cleaned.fileURL)
        let cleanedSeconds = try await Self.durationSeconds(of: cleaned.fileURL)
        XCTAssertFalse(cleanedHasLocation)
        XCTAssertGreaterThan(cleanedSeconds, 0)
        XCTAssertEqual(cleaned.format, .quickTime)
    }

    // MARK: - Crediting a filmer

    /// The search goes into a PostgREST `or=(...)` filter, where commas,
    /// parentheses and wildcards are syntax, not text.
    func testFilmerSearchTextCannotBreakOutOfTheFilter() {
        XCTAssertEqual(FilmerSearch.pattern(for: "  rider "), "*rider*")
        XCTAssertEqual(FilmerSearch.pattern(for: "a,b(c)*d%e"), "*abcde*")
        XCTAssertNil(FilmerSearch.pattern(for: " ,() "))
    }

    func testAFilmerResultShowsTheirNameOrUsername() {
        let named = FilmerSearchRow(id: filmerID, username: "rider.okafor", firstName: "Rider", lastName: "Okafor", avatarURL: "a.jpg")
        let unnamed = FilmerSearchRow(id: filmerID, username: "rider.okafor", firstName: " ", lastName: nil, avatarURL: nil)

        XCTAssertEqual(named.creditedFilmer, CreditedFilmer(id: filmerID, name: "Rider Okafor", avatarURL: "a.jpg"))
        XCTAssertEqual(unnamed.creditedFilmer.name, "rider.okafor")
    }

    // MARK: - Fixtures

    private func readyDraft() -> PostClipDraft {
        var draft = PostClipDraft(posterID: posterID, posterIsFilmer: false)
        draft.video = ClipVideo(fileURL: URL(fileURLWithPath: "/tmp/a.mov"), format: .quickTime)
        return draft
    }

    /// Nonisolated: AVMetadataItem isn't Sendable, so it never leaves here.
    private nonisolated static func movieHasLocation(at url: URL) async throws -> Bool {
        let items = try await AVURLAsset(url: url).load(.metadata)
        return items.contains { item in
            item.identifier == .quickTimeMetadataLocationISO6709
                || item.identifier == .commonIdentifierLocation
                || item.commonKey == .commonKeyLocation
        }
    }

    private nonisolated static func durationSeconds(of url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }

    /// One second of black 64x64 frames, tagged with a location the way the
    /// Camera app tags footage.
    private nonisolated static func writeMovieWithLocation() async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let location = AVMutableMetadataItem()
        location.identifier = .quickTimeMetadataLocationISO6709
        location.value = "+42.3601-071.0589/" as NSString
        location.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [location]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 64
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64,
            kCVPixelBufferHeightKey as String: 64
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        for frame in 0..<30 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, String(describing: writer.error))
        return url
    }
}

@MainActor
final class FakePostClipAPI: PostClipAPI {
    var stripError: Error?
    var uploadError: Error?
    var insertError: Error?

    private(set) var calls: [String] = []
    private(set) var uploadedPaths: [String] = []
    private(set) var inserted: [NewClip] = []
    private(set) var removedPaths: [String] = []

    func strippedCopy(of video: ClipVideo) async throws -> ClipVideo {
        calls.append("strip")
        if let stripError { throw stripError }
        return video
    }

    func upload(_ video: ClipVideo, to path: String) async throws {
        calls.append("upload")
        if let uploadError { throw uploadError }
        uploadedPaths.append(path)
    }

    func insert(_ clip: NewClip) async throws {
        calls.append("insert")
        if let insertError { throw insertError }
        inserted.append(clip)
    }

    func removeVideo(at path: String) async {
        calls.append("remove")
        removedPaths.append(path)
    }
}
