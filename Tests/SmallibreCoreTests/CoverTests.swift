import XCTest
@testable import SmallibreCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

final class CoverTests: XCTestCase, @unchecked Sendable {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private var fixture: URL { Bundle.module.url(forResource: "Small Hours", withExtension: "epub", subdirectory: "Fixtures")! }

    private func imageData(width: Int = 800, height: Int = 1200, color: (CGFloat, CGFloat, CGFloat) = (0.8, 0.2, 0.1), format: UTType = .png) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output, format.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    func testCustomCoverEmbedsInPreparedEPUBAndPreservesOriginal() async throws {
        let folder = try root(), destination = try root(), store = try LibraryStore(root: folder)
        let sourceBytes = try Data(contentsOf: fixture)
        let imported = try await store.importBook(from: fixture).book
        XCTAssertFalse(imported.hasCustomCover)
        XCTAssertEqual(imported.coverRevision, 0)
        let cover = try imageData()
        let updated = try await store.setCustomCover(for: imported.id, from: cover)
        XCTAssertTrue(updated.hasCustomCover)
        XCTAssertEqual(updated.coverRevision, 1)
        let customURL = folder.appendingPathComponent("covers/\(imported.hash).custom.jpg")
        let thumbnailURL = folder.appendingPathComponent("covers/\(imported.hash).custom.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: customURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumbnailURL.path))
        let normalized = try CoverImage.normalize(cover)
        XCTAssertEqual(try Data(contentsOf: customURL), normalized)
        XCTAssertEqual(try Data(contentsOf: thumbnailURL).prefix(8), Data([137, 80, 78, 71, 13, 10, 26, 10]))

        let prepared = try await store.preparedData(for: updated.id)
        XCTAssertNotEqual(prepared, sourceBytes)
        let output = try EPUBBook(data: prepared)
        XCTAssertEqual(output.metadata.cover, normalized)
        let package = try SafeXML.document(output.archive.data(named: output.packagePath))
        XCTAssertEqual(try package.nodes(forXPath: "//*[local-name()='manifest']/*[local-name()='item'][contains(@properties,'cover-image')]").count, 1)
        XCTAssertEqual(try package.nodes(forXPath: "//*[local-name()='metadata']/*[local-name()='meta'][@name='cover']").count, 0)
        let exported = try await store.export(updated.id, to: destination)
        XCTAssertEqual(try EPUBBook(data: Data(contentsOf: exported)).metadata.cover, normalized)
        let originalURL = try await store.originalURL(for: updated.id)
        XCTAssertEqual(try Data(contentsOf: originalURL), sourceBytes)
        XCTAssertEqual(try Data(contentsOf: fixture), sourceBytes)

        let reopened = try LibraryStore(root: folder)
        let saved = try await reopened.books()[0]
        XCTAssertTrue(saved.hasCustomCover)
        XCTAssertEqual(saved.coverRevision, 1)
        let reopenedPrepared = try await reopened.preparedData(for: saved.id)
        XCTAssertEqual(reopenedPrepared, prepared)
    }

    func testCustomCoverFeedsKindleConversionAndRestoresCachedOriginal() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let imported = try await store.importBook(from: fixture).book
        let before = try await store.prepareKindleArtifact(for: imported.id)
        let cover = try imageData(width: 400, height: 600, color: (0.1, 0.4, 0.8))
        let normalized = try CoverImage.normalize(cover)
        let updated = try await store.setCustomCover(for: imported.id, from: cover)
        let prepared = try await store.preparedData(for: updated.id)
        let document = try AZW3PrototypeDocument(prepared, production: true)
        let index = try XCTUnwrap(document.coverIndex)
        XCTAssertEqual(document.resources[index].data, normalized)
        let after = try await store.prepareKindleArtifact(for: updated.id)
        XCTAssertNotEqual(before.id, after.id)
        XCTAssertNotEqual(before.provenance.preparedInputSHA256, after.provenance.preparedInputSHA256)
        try AZW3Converter.validate(after.verifiedData())
        let exportFolder = try root()
        let exported = try await store.exportKindleArtifact(before, to: exportFolder)
        XCTAssertEqual(try Data(contentsOf: exported), try before.verifiedData())
        let restored = try await store.restoreEmbeddedCover(for: updated.id)
        XCTAssertFalse(restored.hasCustomCover)
        XCTAssertEqual(restored.coverRevision, 2)
        let again = try await store.prepareKindleArtifact(for: restored.id)
        XCTAssertEqual(again.id, before.id)
        XCTAssertEqual(try again.verifiedData(), try before.verifiedData())
    }

    func testReplacingCoverAndRestoringOriginalBytesAndThumbnail() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let original = try Data(contentsOf: fixture)
        let book = try await store.importBook(from: fixture).book
        let first = try imageData(color: (0.8, 0.1, 0.1))
        let second = try imageData(color: (0.1, 0.7, 0.2))
        _ = try await store.setCustomCover(for: book.id, from: first)
        let replaced = try await store.setCustomCover(for: book.id, from: second)
        XCTAssertEqual(replaced.coverRevision, 2)
        let replacedData = try await store.preparedData(for: book.id)
        XCTAssertEqual(try EPUBBook(data: replacedData).metadata.cover, try CoverImage.normalize(second))
        let restored = try await store.restoreEmbeddedCover(for: book.id)
        XCTAssertFalse(restored.hasCustomCover)
        XCTAssertEqual(restored.coverRevision, 3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("covers/\(book.hash).custom.jpg").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("covers/\(book.hash).custom.png").path))
        let restoredData = try await store.preparedData(for: book.id)
        XCTAssertEqual(restoredData, original)
        let originalURL = try await store.originalURL(for: book.id)
        XCTAssertEqual(try Data(contentsOf: originalURL), original)
    }

    func testEPUB2CoverDeclarationIsReplacedAndEmbeddedCoverRestored() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let archive = try ZIPArchive(data: Data(contentsOf: fixture))
        let packagePath = "EPUB/book.opf"
        var package = String(data: try archive.data(named: packagePath), encoding: .utf8)!
        package = package.replacingOccurrences(of: "version=\"3.0\"", with: "version=\"2.0\"")
            .replacingOccurrences(of: "</metadata>", with: "<meta name=\"cover\" content=\"oldcover\"/></metadata>")
            .replacingOccurrences(of: "</manifest>", with: "<item id=\"oldcover\" href=\"old-cover.png\" media-type=\"image/png\"/></manifest>")
        let oldCover = try imageData(width: 300, height: 450, color: (0.2, 0.5, 0.3))
        let input = folder.appendingPathComponent("old.epub")
        try archive.writing(replacements: [packagePath: Data(package.utf8), "EPUB/old-cover.png": oldCover]).write(to: input)
        let sourceBytes = try Data(contentsOf: input)
        let book = try await store.importBook(from: input).book
        let baseThumbnail = try Data(contentsOf: folder.appendingPathComponent("covers/\(book.hash).png"))
        let embeddedPrepared = try await store.preparedData(for: book.id)
        XCTAssertEqual(embeddedPrepared, sourceBytes)

        let custom = try imageData(color: (0.9, 0.5, 0.1))
        let updated = try await store.setCustomCover(for: book.id, from: custom)
        let prepared = try await store.preparedData(for: updated.id)
        let output = try EPUBBook(data: prepared)
        XCTAssertEqual(output.metadata.cover, try CoverImage.normalize(custom))
        let document = try SafeXML.document(output.archive.data(named: output.packagePath))
        let metas = try document.nodes(forXPath: "//*[local-name()='metadata']/*[local-name()='meta'][@name='cover']")
        XCTAssertEqual(metas.count, 1)
        let coverID = try XCTUnwrap((metas.first as? XMLElement)?.attribute(forName: "content")?.stringValue)
        let item = try document.nodes(forXPath: "//*[local-name()='manifest']/*[local-name()='item'][@id='\(coverID)']").first as? XMLElement
        XCTAssertEqual(item?.attribute(forName: "media-type")?.stringValue, "image/jpeg")
        XCTAssertNil(item?.attribute(forName: "properties"))
        XCTAssertEqual(try document.nodes(forXPath: "//*[local-name()='manifest']/*[local-name()='item'][@id='oldcover']").count, 1)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("covers/\(book.hash).png")), baseThumbnail)

        let restored = try await store.restoreEmbeddedCover(for: book.id)
        XCTAssertFalse(restored.hasCustomCover)
        let restoredData = try await store.preparedData(for: book.id)
        XCTAssertEqual(restoredData, sourceBytes)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("covers/\(book.hash).png")), baseThumbnail)
        let originalURL = try await store.originalURL(for: book.id)
        XCTAssertEqual(try Data(contentsOf: originalURL), sourceBytes)
    }

    func testInvalidCoverAndLegacyRecordsAreHandled() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let imported = try await store.importBook(from: fixture).book
        do { _ = try await store.setCustomCover(for: imported.id, from: Data("not an image".utf8)); XCTFail("Invalid image accepted") } catch {}
        let saved = try await store.books()[0]
        XCTAssertFalse(saved.hasCustomCover)
        XCTAssertEqual(saved.coverRevision, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("covers/\(imported.hash).custom.jpg").path))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        json.removeValue(forKey: "hasCustomCover"); json.removeValue(forKey: "coverRevision")
        let legacy = try JSONDecoder().decode(LibraryBook.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(legacy.hasCustomCover)
        XCTAssertEqual(legacy.coverRevision, 0)
    }
}
