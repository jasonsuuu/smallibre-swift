import XCTest
@testable import SmallibreApp

@MainActor final class AISettingsTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "SmallibreAISettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testEndpointAndModelPersistWhileKeyUsesInjectedStore() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        var storedKey = ""
        var writes = 0
        let settings = AISettings(defaults: defaults, readKey: { storedKey }, writeKey: { storedKey = $0; writes += 1; return true })
        XCTAssertEqual(settings.endpoint, AISettings.defaultEndpoint)
        XCTAssertEqual(settings.endpoint, "https://api.deepseek.com")
        XCTAssertEqual(settings.model, AISettings.defaultModel)
        XCTAssertEqual(settings.model, "deepseek-chat")
        XCTAssertFalse(settings.isConfigured)
        settings.endpoint = "https://example.com/v1"
        settings.model = "model-a"
        settings.apiKey = "secret-1"
        XCTAssertTrue(settings.isConfigured)
        XCTAssertEqual(settings.configuration.endpoint, "https://example.com/v1")
        XCTAssertEqual(settings.configuration.model, "model-a")
        XCTAssertEqual(settings.configuration.apiKey, "secret-1")
        XCTAssertEqual(storedKey, "secret-1")
        XCTAssertEqual(writes, 1)
        XCTAssertFalse(settings.keychainFailed)

        let reloaded = AISettings(defaults: defaults, readKey: { storedKey }, writeKey: { storedKey = $0; writes += 1; return true })
        XCTAssertEqual(reloaded.endpoint, "https://example.com/v1")
        XCTAssertEqual(reloaded.model, "model-a")
        XCTAssertEqual(reloaded.apiKey, "secret-1")
        XCTAssertTrue(reloaded.isConfigured)
    }

    func testRemoteServiceNeedsAPIKeyWhileLocalhostDoesNot() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        var storedKey = ""
        let settings = AISettings(defaults: defaults, readKey: { storedKey }, writeKey: { storedKey = $0; return true })
        // DeepSeek defaults are pre-filled, but without a key the remote service is not configured yet.
        XCTAssertFalse(settings.isConfigured)
        settings.apiKey = "sk-test"
        XCTAssertTrue(settings.isConfigured)
        settings.apiKey = "   "
        XCTAssertFalse(settings.isConfigured)
        settings.endpoint = "http://localhost:11434/v1"
        XCTAssertTrue(settings.isConfigured)
        settings.model = ""
        XCTAssertFalse(settings.isConfigured)
    }

    func testKeychainFailureIsReported() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AISettings(defaults: defaults, readKey: { "" }, writeKey: { _ in false })
        settings.apiKey = "secret"
        XCTAssertTrue(settings.keychainFailed)
        XCTAssertEqual(settings.apiKey, "secret")
    }
}
