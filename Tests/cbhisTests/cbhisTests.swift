import XCTest
@testable import ClipboardCore
#if os(macOS)
import ImageIO
import UniformTypeIdentifiers
#endif

final class ClipboardHistoryTests: XCTestCase {
    private func item(_ text: String) -> [[String: Data]] {
        [["public.utf8-plain-text": Data(text.utf8)]]
    }

    func testKeepsMostRecentThousandAndMovesDuplicatesToFront() {
        var history = ClipboardHistory()
        for number in 0...1000 {
            history.add(items: item("\(number)"))
        }
        XCTAssertEqual(history.entries.count, 1000)
        XCTAssertEqual(history.entries.last?.text, "1")
        history.add(items: item("1"))
        XCTAssertEqual(history.entries.count, 1000)
        XCTAssertEqual(history.entries.first?.text, "1")
        XCTAssertEqual(history.entries.last?.text, "2")
    }

    func testSearchAndPersistencePreserveAllRepresentations() throws {
        var history = ClipboardHistory()
        history.add(items: [["public.utf8-plain-text": Data("Hello World".utf8),
                             "public.html": Data("<b>Hello World</b>".utf8)]])
        history.add(items: [["public.png": Data([0, 1, 2])]])
        history.add(items: [[:]])
        XCTAssertEqual(history.matching("WORLD").count, 1)
        XCTAssertEqual(history.matching("").count, 2)
        let restored = try JSONDecoder().decode(ClipboardHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(restored.entries, history.entries)
    }

    func testDecodingEnforcesLimit() throws {
        let entries = (0...1000).map { ClipboardEntry(items: item("\($0)")) }
        let decoded = try JSONDecoder().decode(ClipboardHistory.self, from: JSONEncoder().encode(entries))
        XCTAssertEqual(decoded.entries.count, 1000)
        XCTAssertEqual(decoded.entries.last?.text, "999")
    }

    func testAddingUnchangedCurrentItemPreservesItsIdentity() {
        var history = ClipboardHistory()
        history.add(items: item("current"))
        let originalID = history.entries[0].id
        history.add(items: item("current"))
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries[0].id, originalID)
    }

    func testAddingAndReorderingDoNotRewriteExistingPayload() throws {
        let directory = try makeHistoryDirectory()
        let persistence = ClipboardHistoryPersistence(directory: directory)
        var history = try persistence.load()
        let image = [["public.png": Data([0, 1, 2]), "public.tiff": Data([3, 4, 5])]]
        history.add(items: image)
        try persistence.save(history)

        let payload = directory.appendingPathComponent("entries/\(history.entries[0].id.uuidString).json")
        let fileManager = FileManager.default
        let oldDate = Date(timeIntervalSince1970: 1_000_000_000)
        try fileManager.setAttributes([.modificationDate: oldDate], ofItemAtPath: payload.path)

        history.add(items: item("new"))
        try persistence.save(history)
        XCTAssertEqual(try fileManager.attributesOfItem(atPath: payload.path)[.modificationDate] as? Date, oldDate)
        XCTAssertEqual(try ClipboardHistoryPersistence(directory: directory).load().entries, history.entries)

        history.add(items: image)
        try persistence.save(history)
        XCTAssertEqual(try fileManager.attributesOfItem(atPath: payload.path)[.modificationDate] as? Date, oldDate)
        XCTAssertEqual(try fileManager.contentsOfDirectory(atPath: payload.deletingLastPathComponent().path).count, 2)
        XCTAssertEqual(try ClipboardHistoryPersistence(directory: directory).load().entries, history.entries)
    }

    func testMigrationKeepsLegacyHistoryUntilIndexCommits() throws {
        let directory = try makeHistoryDirectory()
        let legacy = directory.appendingPathComponent("history.json")
        let order = directory.appendingPathComponent("order.json")
        let original = ClipboardHistory(entries: [
            ClipboardEntry(items: item("legacy")),
            ClipboardEntry(items: [["public.png": Data([1, 2, 3])], ["public.tiff": Data([4, 5])]])
        ])
        let legacyData = try JSONEncoder().encode(original)
        try legacyData.write(to: legacy)

        let persistence = ClipboardHistoryPersistence(directory: directory)
        let history = try persistence.load()
        XCTAssertEqual(history.entries, original.entries)

        // Block the index replacement after the payload writes succeed.
        try FileManager.default.createDirectory(at: order, withIntermediateDirectories: false)
        XCTAssertThrowsError(try persistence.save(history))
        XCTAssertEqual(try Data(contentsOf: legacy), legacyData)
        try FileManager.default.removeItem(at: order)

        let retry = ClipboardHistoryPersistence(directory: directory)
        try retry.save(retry.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(try ClipboardHistoryPersistence(directory: directory).load().entries, original.entries)
    }

    private func makeHistoryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}

#if os(macOS)
final class ClipboardImageThumbnailTests: XCTestCase {
    func testDownsamplesStoredImageWithoutChangingItsAspectRatio() async throws {
        let png = try imageData(type: .png, width: 512, height: 256)
        let history = ClipboardHistory(entries: [ClipboardEntry(items: [[UTType.png.identifier: png]])])
        let data = try JSONEncoder().encode(history)
        let restored = try JSONDecoder().decode(ClipboardHistory.self, from: data)

        let thumbnail = await restored.entries[0].imageThumbnail(maxPixelSize: 128)

        XCTAssertEqual(thumbnail?.width, 128)
        XCTAssertEqual(thumbnail?.height, 64)
    }

    func testFallsBackToValidTIFFAfterCorruptPNGData() async throws {
        let tiff = try imageData(type: .tiff, width: 32, height: 64)
        let invalidPNG = Data([1, 2, 3])
        let entry = ClipboardEntry(items: [
            [UTType.png.identifier: invalidPNG],
            [UTType.png.identifier: invalidPNG, UTType.tiff.identifier: tiff],
        ])

        let thumbnail = await entry.imageThumbnail(maxPixelSize: 64)

        XCTAssertEqual(thumbnail?.width, 32)
        XCTAssertEqual(thumbnail?.height, 64)
    }

    func testUsesOneImageFromTheFirstItemWithADecodableRepresentation() async throws {
        let png = try imageData(type: .png, width: 64, height: 32)
        let tiff = try imageData(type: .tiff, width: 32, height: 64)
        let entry = ClipboardEntry(items: [[UTType.tiff.identifier: tiff], [UTType.png.identifier: png]])

        let thumbnail = await entry.imageThumbnail(maxPixelSize: 64)

        XCTAssertEqual(thumbnail?.width, 32)
        XCTAssertEqual(thumbnail?.height, 64)
    }

    func testDoesNotPreviewNonImageRepresentations() async throws {
        let png = try imageData(type: .png, width: 64, height: 32)
        let entry = ClipboardEntry(items: [[UTType.data.identifier: png, UTType.png.identifier: Data([1, 2, 3])]])

        let thumbnail = await entry.imageThumbnail(maxPixelSize: 64)

        XCTAssertNil(thumbnail)
    }

    private func imageData(type: UTType, width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
#endif
