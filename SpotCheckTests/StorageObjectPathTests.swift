import XCTest
@testable import SpotCheck

/// Every bucket's write policy compares an object's first folder with
/// `auth.uid()::text` (`20261118155808_storage.sql`), and Postgres prints a
/// uuid lowercase. Swift's `uuidString` is uppercase, so a path built from it
/// is refused by RLS. These pin the exact text the policies will compare.
final class StorageObjectPathTests: XCTestCase {

    private let userID = UUID(uuidString: "AD4A9CE9-1B2C-4D3E-8F90-A1B2C3D4E5F6")!
    private let spotID = UUID(uuidString: "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9")!
    private let photoID = UUID(uuidString: "C0FFEE00-1234-4ABC-9DEF-0123456789AB")!

    func testAnAvatarPathStartsWithTheUserIDAsPostgresPrintsIt() {
        let path = StorageObjectPath.avatar(userID: userID, photoID: photoID)

        XCTAssertEqual(path, "ad4a9ce9-1b2c-4d3e-8f90-a1b2c3d4e5f6/c0ffee00-1234-4abc-9def-0123456789ab.jpg")
    }

    func testASpotPhotoPathStartsWithTheOwnerIDAsPostgresPrintsIt() {
        let path = StorageObjectPath.spotPhoto(ownerID: userID, spotID: spotID, photoID: photoID)

        XCTAssertEqual(
            path,
            "ad4a9ce9-1b2c-4d3e-8f90-a1b2c3d4e5f6/0f1e2d3c-4b5a-4978-8695-a4b3c2d1e0f9/c0ffee00-1234-4abc-9def-0123456789ab.jpg"
        )
    }

    func testTheOwnerFolderMatchesAuthUIDForAnyUUID() {
        let id = UUID()

        XCTAssertEqual(StorageObjectPath.ownerFolder(for: id), id.uuidString.lowercased())
    }

    func testEachUploadGetsItsOwnFileName() {
        XCTAssertNotEqual(StorageObjectPath.avatar(userID: userID), StorageObjectPath.avatar(userID: userID))
    }
}
