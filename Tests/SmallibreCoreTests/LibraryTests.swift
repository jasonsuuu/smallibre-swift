import XCTest
@testable import SmallibreCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

final class LibraryTests: XCTestCase, @unchecked Sendable {
    func fixture() -> URL { Bundle.module.url(forResource: "Small Hours", withExtension: "epub", subdirectory: "Fixtures")! }
    func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    func testImportDeduplicatesBytesAndSurvivesDatabaseReopen() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let first = try await store.importBook(from: fixture())
        let second = try await store.importBook(from: fixture())
        XCTAssertEqual(first.book.id, second.book.id)
        XCTAssertTrue(second.isDuplicate)
        let reopened = try LibraryStore(root: folder)
        let books = try await reopened.books()
        XCTAssertEqual(books.count, 1)
        XCTAssertEqual(books[0].metadata.title, "Small Hours")
    }
    func testMetadataAndTypographyExportNeverMutateOriginal() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let sourceBytes = try Data(contentsOf: fixture())
        var book = try await store.importBook(from: fixture()).book
        book.metadata.title = "My Small Hours"
        book.typography = TypographySettings(enabled: true, font: .serif, lineHeight: 1.8, marginPercent: 6)
        try await store.update(book)
        let prepared = try await store.preparedData(for: book.id)
        let output = try EPUBBook(data: prepared)
        XCTAssertEqual(output.metadata.title, "My Small Hours")
        let html = String(data: try output.archive.data(named: "EPUB/chapter1.xhtml"), encoding: .utf8)!
        XCTAssertTrue(html.contains("line-height: 1.8"))
        XCTAssertTrue(html.contains("A book asks for very little"))
        let original = try await store.originalURL(for: book.id)
        XCTAssertEqual(try Data(contentsOf: original), sourceBytes)
        XCTAssertEqual(try Data(contentsOf: fixture()), sourceBytes)
    }
    /// A read-only metadata field must never decide that a book was edited. Embedded cover bytes
    /// are not stored in the library record, so a stale embedded value must not rewrite the file.
    func testReadOnlyMetadataDifferenceKeepsOriginalBytes() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let sourceBytes = try Data(contentsOf: fixture())
        let book = try await store.importBook(from: fixture()).book
        var prepared = try await store.preparedData(for: book.id)
        XCTAssertEqual(prepared, sourceBytes)
        // Rewrite the stored record behind the store, the only way this mismatch arises in practice.
        let database = try Database(url: folder.appendingPathComponent("library.sqlite"))
        var stored = try XCTUnwrap(database.book(column: "id", value: book.id.uuidString))
        stored.metadata.cover = Data("stale embedded cover".utf8)
        try database.save(stored, insert: false)
        prepared = try await store.preparedData(for: book.id)
        XCTAssertEqual(prepared, sourceBytes)
    }
    func testEditableIdentifierAndPublishedDateRewritePreparedEPUB() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let sourceBytes = try Data(contentsOf: fixture())
        var book = try await store.importBook(from: fixture()).book
        book.metadata.identifier = "  urn:isbn:9780000000000  "
        book.metadata.published = "  2024-05-01 "
        try await store.update(book)
        let saved = try await store.books()[0]
        XCTAssertEqual(saved.metadata.identifier, "urn:isbn:9780000000000")
        XCTAssertEqual(saved.metadata.published, "2024-05-01")
        let output = try EPUBBook(data: try await store.preparedData(for: book.id))
        XCTAssertEqual(output.metadata.identifier, "urn:isbn:9780000000000")
        XCTAssertEqual(output.metadata.published, "2024-05-01")
        XCTAssertEqual(output.metadata.publishedYear, "2024")
        let document = try SafeXML.document(output.archive.data(named: output.packagePath))
        let identifier = try document.nodes(forXPath: "//*[local-name()='metadata']/*[local-name()='identifier']").first as? XMLElement
        XCTAssertEqual(identifier?.attribute(forName: "id")?.stringValue, "id")
        let originalURL = try await store.originalURL(for: book.id)
        XCTAssertEqual(try Data(contentsOf: originalURL), sourceBytes)
        // Clearing the publication date removes dc:date; clearing a required EPUB identifier is rejected.
        book.metadata.published = "   "
        try await store.update(book)
        let cleared = try await store.books()[0]
        XCTAssertNil(cleared.metadata.published)
        book.metadata.title = "Should not save"
        book.metadata.identifier = " "
        do { try await store.update(book); XCTFail("Blank EPUB identifier must be rejected") } catch {}
        let unchanged = try await store.books()[0]
        XCTAssertEqual(unchanged.metadata.title, "Small Hours")
        XCTAssertEqual(unchanged.metadata.identifier, "urn:isbn:9780000000000")
    }
    func testExportAvoidsOverwritingExistingFiles() async throws {
        let folder = try root(), destination = try root(), store = try LibraryStore(root: folder)
        let book = try await store.importBook(from: fixture()).book
        let first = try await store.export(book.id, to: destination)
        let original = try Data(contentsOf: first)
        let second = try await store.export(book.id, to: destination)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: first), original)
        XCTAssertEqual(try Data(contentsOf: second), original)
    }
    func testZIPRoundTripRetainsUnchangedContent() throws {
        let epub = try EPUBBook(data: Data(contentsOf: fixture()))
        let output = try ZIPArchive(data: epub.archive.writing(replacements: [:]))
        XCTAssertEqual(try output.data(named: "EPUB/chapter1.xhtml"), try epub.archive.data(named: "EPUB/chapter1.xhtml"))
        XCTAssertEqual(output.names.first, "mimetype")
    }
    func testDeletingBooksRemovesOnlyLibraryRecordsCopiesAndCovers() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let keep = try await store.importBook(from: fixture()).book
        let mobi = Bundle.module.url(forResource: "minimal", withExtension: "mobi", subdirectory: "Fixtures")!
        let removed = try await store.importBook(from: mobi).book
        let original = try await store.originalURL(for: removed.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        // Produce both custom cover files, which must disappear with the book.
        let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 20, height: 30))
        let image = try XCTUnwrap(context.makeImage())
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil); XCTAssertTrue(CGImageDestinationFinalize(destination))
        let updated = try await store.setCustomCover(for: removed.id, from: output as Data)
        let customCover = folder.appendingPathComponent("covers/\(updated.hash).custom.jpg")
        let customThumbnail = folder.appendingPathComponent("covers/\(updated.hash).custom.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: customCover.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: customThumbnail.path))

        try await store.deleteBooks(ids: [updated.id])
        let remaining = try await store.books()
        XCTAssertEqual(remaining.map(\.id), [keep.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: customCover.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: customThumbnail.path))
        let keepURL = try await store.originalURL(for: keep.id)
        XCTAssertEqual(try Data(contentsOf: keepURL), try Data(contentsOf: fixture()))
        do { _ = try await store.originalURL(for: updated.id); XCTFail("Deleted book should not remain in the library") } catch {}

        // Deleting again is harmless, and re-importing creates a fresh library entry.
        try await store.deleteBooks(ids: [updated.id])
        let again = try await store.importBook(from: mobi)
        XCTAssertFalse(again.isDuplicate)
        XCTAssertNotEqual(again.book.id, updated.id)
        XCTAssertEqual(again.book.metadata.title, "A Pocket Library")
        let againURL = try await store.originalURL(for: again.book.id)
        XCTAssertEqual(try Data(contentsOf: againURL), try Data(contentsOf: mobi))
    }
    func testUnsupportedTypographyIsRejectedBeforeChangingLibrary() async throws {
        let folder = try root(), store = try LibraryStore(root: folder)
        let source = try EPUBBook(data: Data(contentsOf: fixture()))
        let opf = String(data: try source.archive.data(named: source.packagePath), encoding: .utf8)!.replacingOccurrences(of: "</metadata>", with: "<meta property=\"rendition:layout\">pre-paginated</meta></metadata>")
        let file = folder.appendingPathComponent("fixed.epub")
        try source.archive.writing(replacements: [source.packagePath: Data(opf.utf8)]).write(to: file)
        var book = try await store.importBook(from: file).book
        book.typography.enabled = true
        do { try await store.update(book); XCTFail("Fixed-layout typography must not be saved") } catch {}
        let saved = try await store.books()
        XCTAssertFalse(saved[0].typography.enabled)
        _ = try await store.preparedData(for: book.id)
    }
}
