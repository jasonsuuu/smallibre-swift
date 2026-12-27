import SwiftUI
import AppKit
import Combine
import SmallibreCore

@MainActor @Observable final class ReaderModel {
    var libraryReady = false
    var selectedIDs: Set<String> = []
    var books: [ReaderBook] = [] {
        didSet {
            selectedIDs.formIntersection(Set(books.map(\.id)))
            deviceHashesCache = nil; transferIndexReady = false
        }
    }
    var generation = UUID() {
        didSet { if generation != oldValue { selectedIDs = [] } }
    }
    var folder: URL?
    /// Display-only device storage from the last helper scan. Cleared whenever the inventory is.
    var capacity: ReaderCapacity?
    var busy = false
    var error: String?
    var status: String?
    var task: Task<Void, Never>?
    var progress = 0.0
    var receipts: [ReaderReceipt] = [] {
        didSet { transferIndexReady = false }
    }
    var rootIdentity: String?
    @ObservationIgnored private var workspaceSubscriptions = Set<AnyCancellable>()
    private var sleeping = false
    private var needsRefreshAfterSleep = false
    private var interruptedBySleep = false
    private var operationID = UUID()
    var localRoot: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Smallibre")
    var helper: URL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("SmallibreReaderHelper")
    private var sentFiles: [URL: Date] = [:]
    @ObservationIgnored private var activeOperationWrites = false
    private struct TransferKey: Hashable { let bookID: UUID; let originalHash: String }
    @ObservationIgnored private var deviceHashesCache: Set<String>?
    @ObservationIgnored private var transfersByOutput: [String: Set<TransferKey>] = [:]
    @ObservationIgnored private var outputsByBook: [TransferKey: Set<String>] = [:]
    @ObservationIgnored private var transferIndexReady = false
    /// Non-empty device hashes, indexed lazily so list rows do not rescan the inventory.
    private var deviceHashes: Set<String> {
        if let cached = deviceHashesCache { return cached }
        let computed = Set(books.map(\.hash).filter { !$0.isEmpty })
        deviceHashesCache = computed
        return computed
    }
    var hashes: Set<String> { deviceHashes }
    enum LibraryMatch: Equatable { case original, converted }
    private func rebuildTransferIndexIfNeeded() {
        guard !transferIndexReady else { return }
        var byOutput: [String: Set<TransferKey>] = [:], byBook: [TransferKey: Set<String>] = [:]
        for receipt in receipts {
            guard let transfer = receipt.transfer, transfer.state == .verified else { continue }
            let artifact = transfer.artifact
            let key = TransferKey(bookID: artifact.provenance.sourceLibraryID, originalHash: artifact.provenance.sourceOriginalSHA256.value)
            let output = artifact.outputSHA256.value
            byOutput[output, default: []].insert(key)
            byBook[key, default: []].insert(output)
        }
        transfersByOutput = byOutput; outputsByBook = byBook; transferIndexReady = true
    }
    /// Display-only provenance association; device mutations still use scanned identities and hashes.
    func libraryMatch(_ book: LibraryBook, deviceHash: String) -> LibraryMatch? {
        guard !deviceHash.isEmpty else { return nil }
        if book.hash == deviceHash { return .original }
        rebuildTransferIndexIfNeeded()
        let key = TransferKey(bookID: book.id, originalHash: book.hash)
        return transfersByOutput[deviceHash]?.contains(key) == true ? .converted : nil
    }
    func deviceMatch(_ book: LibraryBook) -> LibraryMatch? {
        if deviceHashes.contains(book.hash) { return .original }
        rebuildTransferIndexIfNeeded()
        let key = TransferKey(bookID: book.id, originalHash: book.hash)
        guard let outputs = outputsByBook[key], !outputs.isDisjoint(with: deviceHashes) else { return nil }
        return .converted
    }
    func visibleBooks(search: String, sort: AppModel.Sort = .recent, reversed: Bool = false) -> [ReaderBook] {
        let filtered = books.filter { search.isEmpty || ($0.title + " " + ($0.metadata?.authors.joined(separator: " ") ?? "")).localizedStandardContains(search) }
        let result = ordered(filtered, at: folder, sort: sort)
        return reversed ? Array(result.reversed()) : result
    }
    func selectedBooks(search: String) -> [ReaderBook] {
        visibleBooks(search: search).filter { selectedIDs.contains($0.id) }
    }
    func libraryBook(deviceHash: String?, library: [LibraryBook]) -> LibraryBook? {
        guard let deviceHash, !deviceHash.isEmpty else { return nil }
        return library.first { libraryMatch($0, deviceHash: deviceHash) == .original }
            ?? library.first { libraryMatch($0, deviceHash: deviceHash) == .converted }
    }
    func libraryLabel(for item: ReaderBook, library: [LibraryBook]) -> String {
        if library.contains(where: { libraryMatch($0, deviceHash: item.hash) == .original }) { return L("In library") }
        return library.contains(where: { libraryMatch($0, deviceHash: item.hash) == .converted }) ? L("Converted copy") : L("On device")
    }
    init(notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        notificationCenter.publisher(for: NSWorkspace.didMountNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                if let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL { self?.mounted(url) }
            }.store(in: &workspaceSubscriptions)
        notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                if let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL { self?.disconnected(url) }
            }.store(in: &workspaceSubscriptions)
        notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.systemWillSleep() }.store(in: &workspaceSubscriptions)
        notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.systemDidWake() }.store(in: &workspaceSubscriptions)
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.title = L("Choose Kindle documents folder"); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        if panel.runModal() == .OK, let url = panel.url { connect(url) }
    }
    func discover() {
        guard libraryReady, !sleeping, !needsRefreshAfterSleep, !busy else { return }
        // Existence and directory scanning are delegated to the helper, never to the UI thread.
        connect(URL(fileURLWithPath: "/Volumes/Kindle/documents"))
    }
    /// Applies the mount rule to volumes that were already connected before the app started.
    func discoverMounted(volumes: [URL]? = nil) {
        guard folder == nil else { return }
        let mounted = volumes ?? FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        for volume in mounted where folder == nil { self.mounted(volume) }
    }
    func mounted(_ volume: URL) {
        guard libraryReady, !sleeping, !needsRefreshAfterSleep, !busy else { return }
        let path = volume.standardizedFileURL.path
        if let folder {
            let selected = folder.standardizedFileURL.path
            guard selected == path || selected.hasPrefix(path + "/") else { return }
            connect(folder)
        } else if path == "/Volumes/Kindle" {
            discover()
        }
    }
    func systemWillSleep() {
        guard !sleeping else { return }
        sleeping = true
        interruptedBySleep = interruptedBySleep || busy
        needsRefreshAfterSleep = needsRefreshAfterSleep || busy || folder != nil
        task?.cancel(); task = nil; operationID = UUID(); busy = false; activeOperationWrites = false
        generation = UUID(); rootIdentity = nil; books = []; capacity = nil
        if needsRefreshAfterSleep { status = L("Reader paused for system sleep. Refresh after waking.") }
    }
    func systemDidWake() {
        guard sleeping else { return }
        sleeping = false
        if needsRefreshAfterSleep {
            status = L("Refresh the reader before continuing.") +
                (interruptedBySleep ? L(" Writes may have finished; check Backups & history before retrying.") : "")
        }
    }
    func connect(_ url: URL) {
        guard libraryReady, !sleeping else { return }
        cancel(); generation = UUID(); folder = url; rootIdentity = nil; books = []; capacity = nil; refresh()
    }
    func refresh(full: Bool = false) {
        guard libraryReady, !sleeping, !busy, let folder else { return }
        let request = ReaderRequest(action: "scan", root: folder, connection: generation, rootIdentity: rootIdentity, localRoot: localRoot, fullScan: full)
        let token = begin(L("Reading device books…"))
        task = Task {
            defer { finish(token) }
            do {
                let response = try await ReaderClient.perform(request, executable: helper)
                guard operationID == token else { return }
                books = ordered(response.books ?? [], at: folder); rootIdentity = response.rootIdentity; capacity = response.capacity
                needsRefreshAfterSleep = false; interruptedBySleep = false
                status = L("%d books · refreshed just now", books.count)
            } catch is CancellationError {} catch {
                guard operationID == token else { return }
                books = []; rootIdentity = nil; capacity = nil; generation = UUID()
                if !FileManager.default.fileExists(atPath: folder.path) {
                    // The reader is no longer mounted: return to the discovery state instead of a dead alert.
                    self.folder = nil; self.error = nil
                    status = L("No mounted Kindle")
                } else {
                    self.error = error.localizedDescription
                    status = L("Scan stopped. Reconnect if needed, then Refresh.")
                }
            }
        }
    }
    func cancel() {
        let writes = activeOperationWrites
        task?.cancel(); task = nil; operationID = UUID(); busy = false; activeOperationWrites = false
        status = writes ? L("Stopped. Writes may have finished; refresh and check Backups & history before retrying.") : L("Stopped.")
        reloadHistory()
    }
    func disconnected(_ url: URL) {
        guard let folder else { return }
        let root = url.standardizedFileURL.path, selected = folder.standardizedFileURL.path
        guard selected == root || selected.hasPrefix(root + "/") else { return }
        cancel(); generation = UUID(); books = []; capacity = nil; self.folder = nil; rootIdentity = nil; status = L("Kindle disconnected")
    }
    private func begin(_ message: String, writes: Bool = false) -> UUID {
        let token = UUID(); operationID = token; busy = true; progress = 0; status = message; error = nil; activeOperationWrites = writes; return token
    }
    private func finish(_ token: UUID) { if operationID == token { busy = false; task = nil; activeOperationWrites = false; reloadHistory() } }
    func reloadHistory() { receipts = ReaderReceipt.list(localRoot: localRoot) }
    func run(_ action: String, books selected: [ReaderBook], model: AppModel, metadata: BookMetadata? = nil, edit: Bool = false) {
        guard libraryReady, !sleeping, !busy, let folder, rootIdentity != nil else { return }
        localRoot = model.root
        let connection = generation, identity = rootIdentity
        let token = begin(L("Starting device operation…"), writes: true)
        task = Task {
            var done = 0, failures: [String] = []
            defer { finish(token) }
            for book in selected {
                if Task.isCancelled || operationID != token { return }
                status = L("%@ · %d of %d · %@", Self.operationTitle(action), done + failures.count + 1, selected.count, book.title)
                do {
                    let request = ReaderRequest(action: action, root: folder, connection: connection, rootIdentity: identity, book: book, localRoot: localRoot, metadata: metadata)
                    let result = try await ReaderClient.perform(request, executable: helper)
                    guard operationID == token else { return }
                    if let imported = result.imported {
                        await model.reload(); model.selection = imported.id
                        if edit { model.editing = imported }
                    }
                    if action == "delete" { books.removeAll { $0.id == book.id } }
                    done += 1; progress = Double(done + failures.count) / Double(selected.count)
                } catch is CancellationError { return }
                catch {
                    failures.append("\(book.title): \(error.localizedDescription)")
                    // Stop at the first error: remaining items have not been touched.
                    break
                }
            }
            guard operationID == token else { return }
            status = L("%d completed", done) + (failures.isEmpty ? "" : L(" · stopped on an error; remaining books unchanged"))
            if !failures.isEmpty { error = failures.joined(separator: "\n") }
            if action == "metadata", done > 0 { finish(token); refresh(full: true) }
        }
    }
    /// One user action owns discovery, conversion and transfer. Only discovery failure
    /// opens the manual fallback; conversion/write failures must never replay a send.
    func sendToDevice(_ book: LibraryBook, model: AppModel) {
        guard libraryReady, !sleeping, !busy, model.operation == nil, deviceMatch(book) == nil, let store = model.store else { return }
        guard !needsRefreshAfterSleep else {
            model.error = L("Refresh or reconnect the reader after sleep before sending. Check Backups & history before retrying an interrupted write.")
            return
        }
        guard ["EPUB", "MOBI", "AZW3"].contains(book.metadata.format) else {
            model.transferBook = book
            return
        }
        localRoot = model.root
        let destination = folder ?? URL(fileURLWithPath: "/Volumes/Kindle/documents")
        let connection = generation, expectedIdentity = rootIdentity
        let token = begin(L("Checking connected Kindle…"), writes: true)
        model.error = nil
        task = Task {
            defer { finish(token) }
            let identity: String
            do {
                try Task.checkCancellation()
                guard operationID == token else { return }
                let response = try await ReaderClient.perform(
                    ReaderRequest(action: "scan", root: destination, connection: connection,
                                  rootIdentity: expectedIdentity, localRoot: localRoot), executable: helper)
                try Task.checkCancellation()
                guard operationID == token else { return }
                guard let verifiedIdentity = response.rootIdentity else { throw BookError.invalid(L("Device identity unavailable")) }
                identity = verifiedIdentity
                folder = destination; rootIdentity = identity; books = ordered(response.books ?? [], at: destination); capacity = response.capacity
                reloadHistory()
                if deviceMatch(book) != nil { status = L("Already on device"); return }
            } catch is CancellationError { return }
            catch {
                guard operationID == token else { return }
                self.error = L("Could not access the Kindle automatically. Connect it and choose its books folder. ") + error.localizedDescription
                model.transferBook = book
                return
            }
            do {
                var artifact: PreparedBookArtifact?
                if book.metadata.format == "EPUB" {
                    status = L("Preparing Kindle copy…")
                    artifact = try await store.prepareKindleArtifact(for: book.id)
                }
                try Task.checkCancellation()
                guard operationID == token else { return }
                status = L("Sending and verifying book…")
                let request = ReaderRequest(action: artifact == nil ? "send" : "sendArtifact",
                    root: destination, connection: connection, rootIdentity: identity,
                    localRoot: localRoot, libraryBookID: book.id, preparedArtifact: artifact)
                let result = try await ReaderClient.perform(request, executable: helper, timeout: 60)
                guard operationID == token else { return }
                status = L("Sent and verified · %@", result.file?.lastPathComponent ?? book.metadata.title)
                if let artifact, !artifact.warnings.isEmpty {
                    status = (status ?? L("Sent and verified")) + L(" · Conversion notes are saved in Backups & history.")
                }
                model.status = status
                await refreshAfterSend(result, destination: destination, connection: connection, identity: identity, token: token)
            } catch is CancellationError {} catch {
                guard operationID == token else { return }
                self.error = error.localizedDescription; model.error = error.localizedDescription
            }
        }
    }
    func send(_ book: LibraryBook, destination: URL, model: AppModel, artifact: PreparedBookArtifact? = nil, updateInventory: Bool = true) {
        guard libraryReady, !sleeping, !busy else { return }
        guard !needsRefreshAfterSleep else {
            error = L("Refresh or reconnect the reader after sleep before sending. Check Backups & history before retrying an interrupted write.")
            model.error = error; return
        }
        if let artifact, artifact.provenance.sourceLibraryID != book.id {
            model.error = L("The prepared Kindle copy belongs to a different book."); return
        }
        localRoot = model.root
        let token = begin(L("Sending and verifying book…"), writes: true)
        let connection = UUID()
        let request = ReaderRequest(action: artifact == nil ? "send" : "sendArtifact", root: destination, connection: connection, rootIdentity: nil, localRoot: localRoot, libraryBookID: book.id, preparedArtifact: artifact)
        task = Task {
            defer { finish(token) }
            do {
                try Task.checkCancellation()
                guard operationID == token else { return }
                let result = try await ReaderClient.perform(request, executable: helper, timeout: 60)
                guard operationID == token else { return }
                status = L("Sent and verified · %@", result.file?.lastPathComponent ?? book.metadata.title)
                model.status = status
                if updateInventory {
                    await refreshAfterSend(result, destination: destination, connection: connection, identity: nil, token: token)
                }
            } catch is CancellationError {} catch { if operationID == token { self.error = error.localizedDescription; model.error = error.localizedDescription } }
        }
    }
    private func ordered(_ scanned: [ReaderBook], at root: URL?, sort: AppModel.Sort = .recent) -> [ReaderBook] {
        func date(_ book: ReaderBook) -> Date {
            if let root, let sent = sentFiles[root.appendingPathComponent(book.relativePath).standardizedFileURL] { return sent }
            return book.addedAt ?? .distantPast
        }
        return scanned.sorted {
            switch sort {
            case .recent:
                let left = date($0), right = date($1)
                if left != right { return left > right }
            case .author:
                let left = $0.metadata?.authors.joined(separator: ", ") ?? ""
                let right = $1.metadata?.authors.joined(separator: ", ") ?? ""
                if left.isEmpty != right.isEmpty { return !left.isEmpty }
                let comparison = left.localizedStandardCompare(right)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .format:
                let left = $0.formatLabel, right = $1.formatLabel
                let comparison = left.localizedStandardCompare(right)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .title, .series: break
            }
            let comparison = $0.title.localizedStandardCompare($1.title)
            return comparison == .orderedSame ? $0.relativePath < $1.relativePath : comparison == .orderedAscending
        }
    }
    private func refreshAfterSend(_ result: ReaderResponse, destination: URL, connection: UUID, identity: String?, token: UUID) async {
        guard operationID == token else { return }
        if folder != destination || generation != connection { books = [] }
        folder = destination; generation = connection; rootIdentity = identity
        if let file = result.file { sentFiles[file.standardizedFileURL] = Date() }
        reloadHistory()
        do {
            let response = try await ReaderClient.perform(
                ReaderRequest(action: "scan", root: destination, connection: connection,
                              rootIdentity: identity, localRoot: localRoot), executable: helper)
            guard operationID == token else { return }
            folder = destination; generation = connection; rootIdentity = response.rootIdentity; capacity = response.capacity
            books = ordered(response.books ?? [], at: destination)
        } catch is CancellationError {} catch {
            guard operationID == token else { return }
            self.error = L("The book was sent and verified, but the device list could not refresh. Refresh the reader before sending again. ") + error.localizedDescription
        }
    }
    func download(_ book: ReaderBook, model: AppModel, edit: Bool = false) { run("download", books: [book], model: model, edit: edit) }

    /// Human-readable name for a helper action, shared by progress text and receipt rows.
    static func operationTitle(_ action: String) -> String {
        switch action {
        case "delete": L("Delete")
        case "metadata": L("Update details")
        case "download": L("Download to library")
        case "copy": L("Save file backups")
        case "send", "sendArtifact": L("Send to device")
        default: action.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
