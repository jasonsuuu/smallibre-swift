import XCTest
import AppKit
@testable import SmallibreApp
@testable import SmallibreCore

@MainActor final class ReaderLifecycleTests: XCTestCase {
    func testUnrelatedMountDoesNotDiscardChosenReader() {
        let reader = ReaderModel()
        reader.libraryReady = true
        reader.folder = URL(fileURLWithPath: "/tmp/chosen-reader")
        reader.rootIdentity = "verified"
        let generation = reader.generation
        reader.mounted(URL(fileURLWithPath: "/Volumes/Installer"))
        XCTAssertEqual(reader.folder?.path, "/tmp/chosen-reader")
        XCTAssertEqual(reader.rootIdentity, "verified")
        XCTAssertEqual(reader.generation, generation)
        XCTAssertFalse(reader.busy)
    }

    func testSleepInvalidatesSelectionAndWakeDoesNotRestartWork() async throws {
        let reader = ReaderModel()
        reader.libraryReady = true
        reader.localRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        reader.folder = URL(fileURLWithPath: "/tmp/chosen-reader")
        reader.rootIdentity = "verified"
        let generation = reader.generation
        let operation = Task { try await Task.sleep(for: .seconds(30)) }
        reader.task = Task { _ = try? await operation.value }
        let readerTask = reader.task
        reader.busy = true
        reader.systemWillSleep()
        XCTAssertTrue(readerTask!.isCancelled)
        XCTAssertNil(reader.rootIdentity)
        XCTAssertNotEqual(reader.generation, generation)
        reader.refresh()
        reader.discover()
        reader.connect(URL(fileURLWithPath: "/tmp/other"))
        XCTAssertFalse(reader.busy)
        XCTAssertEqual(reader.folder?.path, "/tmp/chosen-reader")
        reader.systemDidWake()
        XCTAssertFalse(reader.busy)
        XCTAssertNil(reader.task)
        XCTAssertNil(reader.rootIdentity)
        XCTAssertTrue(reader.status?.hasSuffix(L(" Writes may have finished; check Backups & history before retrying.")) == true)
        operation.cancel()
    }
}

extension ReaderLifecycleTests {
    func testWorkspaceSleepNotificationsWorkWithoutAView() async {
        let center = NotificationCenter()
        let reader = ReaderModel(notificationCenter: center)
        reader.libraryReady = true
        reader.folder = URL(fileURLWithPath: "/tmp/reader")
        reader.rootIdentity = "verified"
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        // Drain the main queue used by the workspace subscriptions.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertNil(reader.rootIdentity)
        reader.refresh()
        XCTAssertFalse(reader.busy)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertFalse(reader.busy)
        XCTAssertTrue(reader.status?.contains(L("Refresh the reader before continuing.")) == true)
    }

    func testKindleMountStartsDiscoveryButSimilarVolumeNameDoesNot() {
        let reader = ReaderModel()
        reader.libraryReady = true
        reader.localRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        reader.mounted(URL(fileURLWithPath: "/Volumes/KindleBackup"))
        XCTAssertNil(reader.folder)
        XCTAssertFalse(reader.busy)
        reader.mounted(URL(fileURLWithPath: "/Volumes/Kindle"))
        XCTAssertEqual(reader.folder?.path, "/Volumes/Kindle/documents")
        XCTAssertTrue(reader.busy)
        // Cancel before the main-actor task launches; never access a real device.
        reader.systemWillSleep()
    }

    func testStartupDiscoversAlreadyMountedKindleOnly() {
        let reader = ReaderModel()
        reader.libraryReady = true
        reader.localRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        reader.discoverMounted(volumes: [URL(fileURLWithPath: "/"), URL(fileURLWithPath: "/Volumes/KindleBackup")])
        XCTAssertNil(reader.folder)
        XCTAssertFalse(reader.busy)
        reader.discoverMounted(volumes: [URL(fileURLWithPath: "/"), URL(fileURLWithPath: "/Volumes/Kindle")])
        XCTAssertEqual(reader.folder?.path, "/Volumes/Kindle/documents")
        XCTAssertTrue(reader.busy)
        reader.systemWillSleep()
    }

    func testStartupDiscoveryWaitsForLibraryAndKeepsChosenFolder() {
        let reader = ReaderModel()
        reader.discoverMounted(volumes: [URL(fileURLWithPath: "/Volumes/Kindle")])
        XCTAssertNil(reader.folder)
        reader.libraryReady = true
        reader.folder = URL(fileURLWithPath: "/tmp/chosen-reader")
        reader.discoverMounted(volumes: [URL(fileURLWithPath: "/Volumes/Kindle")])
        XCTAssertEqual(reader.folder?.path, "/tmp/chosen-reader")
        XCTAssertFalse(reader.busy)
    }
    func testMissingFolderReturnsToDiscoveryWithoutAnErrorAlert() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let helper = root.appendingPathComponent("helper")
        try Data("#!/bin/sh\nprintf '%s' '{\"error\":\"Reader folder is unavailable.\"}'\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let reader = ReaderModel()
        reader.libraryReady = true
        reader.localRoot = root.appendingPathComponent("local")
        reader.helper = helper
        reader.folder = root.appendingPathComponent("missing-reader")
        reader.refresh()
        await reader.task?.value
        XCTAssertNil(reader.folder)
        XCTAssertNil(reader.error)
        XCTAssertEqual(reader.status, L("No mounted Kindle"))
        XCTAssertFalse(reader.busy)
    }
    func testCancellingScanReportsPlainStop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let helper = root.appendingPathComponent("helper")
        try Data("#!/bin/sh\nsleep 5\nprintf '%s' '{}'\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let reader = ReaderModel()
        reader.libraryReady = true
        reader.localRoot = root.appendingPathComponent("local")
        reader.helper = helper
        reader.folder = root
        reader.refresh()
        let task = reader.task
        reader.cancel()
        XCTAssertEqual(reader.status, L("Stopped."))
        await task?.value
    }
}

extension ReaderLifecycleTests {
    func testSendIsBlockedAfterSleepAndCancellationBeforeLaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = AppModel(rootOverride: root)
        let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Tests/SmallibreCoreTests/Fixtures/Small Hours.epub")
        let book = try await XCTUnwrap(model.store).importBook(from: fixture).book
        let destination = root.appendingPathComponent("untouched-reader")
        model.reader.folder = destination
        model.reader.systemWillSleep()
        model.reader.systemDidWake()
        model.reader.send(book, destination: destination, model: model)
        XCTAssertFalse(model.reader.busy)
        XCTAssertEqual(model.error, L("Refresh or reconnect the reader after sleep before sending. Check Backups & history before retrying an interrupted write."))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))

        let fresh = AppModel(rootOverride: root)
        fresh.reader.send(book, destination: destination, model: fresh)
        XCTAssertTrue(fresh.reader.busy)
        fresh.reader.cancel()
        await Task.yield()
        XCTAssertFalse(fresh.reader.busy)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }
}
