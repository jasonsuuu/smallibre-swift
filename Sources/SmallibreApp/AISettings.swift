import Foundation
import Observation
import Security
import SmallibreCore

/// Stores AI Fill connection details. Defaults target DeepSeek's OpenAI-compatible Chat
/// Completions API; any other compatible endpoint can still be entered. Endpoint and model
/// live in UserDefaults; the API key lives in the macOS Keychain so it never lands in
/// preferences or library records.
@MainActor
@Observable
final class AISettings {
    static let shared = AISettings()
    static let endpointKey = "ai.endpoint"
    static let modelKey = "ai.model"
    static let defaultEndpoint = "https://api.deepseek.com"
    static let defaultModel = "deepseek-chat"

    private let defaults: UserDefaults
    private let writeKey: (String) -> Bool

    var endpoint: String { didSet { if endpoint != oldValue { defaults.set(endpoint, forKey: Self.endpointKey) } } }
    var model: String { didSet { if model != oldValue { defaults.set(model, forKey: Self.modelKey) } } }
    var apiKey: String { didSet { if apiKey != oldValue { keychainFailed = !writeKey(apiKey) } } }
    private(set) var keychainFailed = false

    init(defaults: UserDefaults = .standard,
         readKey: @escaping () -> String = { AIKeychain.read() },
         writeKey: @escaping (String) -> Bool = { AIKeychain.write($0) }) {
        self.defaults = defaults
        self.writeKey = writeKey
        self.endpoint = defaults.string(forKey: Self.endpointKey) ?? Self.defaultEndpoint
        self.model = defaults.string(forKey: Self.modelKey) ?? Self.defaultModel
        self.apiKey = readKey()
    }

    var configuration: AIMetadataConfiguration {
        AIMetadataConfiguration(endpoint: endpoint, model: model, apiKey: apiKey)
    }
    /// Remote services such as DeepSeek need an API key; a model on localhost may run without one.
    var isConfigured: Bool {
        let configuration = configuration
        return configuration.isConfigured && configuration.chatCompletionsURL != nil
            && (!configuration.requiresAPIKey || configuration.hasAPIKey)
    }
}

enum AIKeychain {
    static let service = "com.smallibre.app.ai"
    static let account = "api-key"

    static func read() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    @discardableResult
    static func write(_ value: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        guard !value.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(value.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
