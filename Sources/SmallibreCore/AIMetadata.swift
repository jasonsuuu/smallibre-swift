import Foundation
import CoreFoundation

/// Connection details for an OpenAI-compatible Chat Completions service used by AI Fill.
/// The API key lives in the app's Keychain, not in this value or in the library database.
public struct AIMetadataConfiguration: Sendable, Equatable {
    public var endpoint: String
    public var model: String
    public var apiKey: String
    public init(endpoint: String = "", model: String = "", apiKey: String = "") {
        self.endpoint = endpoint; self.model = model; self.apiKey = apiKey
    }
    public var trimmedEndpoint: String { endpoint.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var trimmedModel: String { model.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isConfigured: Bool { !trimmedEndpoint.isEmpty && !trimmedModel.isEmpty }
    public var hasAPIKey: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Resolves a base URL or a full Chat Completions URL. HTTPS is required except for localhost.
    public var chatCompletionsURL: URL? { Self.resolve(trimmedEndpoint) }
    /// Local endpoints (for example Ollama) may omit the API key; remote services require one.
    public var requiresAPIKey: Bool {
        guard let host = chatCompletionsURL?.host?.lowercased() else { return true }
        return !(host == "localhost" || host == "127.0.0.1" || host == "::1")
    }
    /// DeepSeek's Chat Completions API offers a server-side web search tool that lets AI Fill
    /// look up and verify a real ISBN instead of guessing. Other OpenAI-compatible endpoints
    /// do not understand that tool, so it is only requested for DeepSeek hosts.
    public var supportsWebSearch: Bool {
        guard let host = chatCompletionsURL?.host?.lowercased() else { return false }
        return host == "deepseek.com" || host.hasSuffix(".deepseek.com")
    }

    static func resolve(_ raw: String) -> URL? {
        guard !raw.isEmpty else { return nil }
        let withScheme = raw.contains("://") ? raw : "https://" + raw
        guard var components = URLComponents(string: withScheme), let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil, components.query == nil, components.fragment == nil else { return nil }
        let local = host == "localhost" || host == "127.0.0.1" || host == "::1"
        let scheme = components.scheme?.lowercased()
        guard scheme == "https" || (scheme == "http" && local) else { return nil }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if !path.lowercased().hasSuffix("/chat/completions") { path += "/chat/completions" }
        components.path = path
        return components.url
    }
}

/// The form values sent to AI Fill. Book contents are never part of this value.
public struct AIMetadataInput: Sendable, Equatable {
    public var title: String
    public var authors: [String]
    public var language: String
    public var publisher: String
    public var identifier: String
    public var published: String
    public var description: String
    public var tags: [String]
    public var series: String
    public var seriesNumber: String
    public var filename: String
    public var format: String
    public init(title: String = "", authors: [String] = [], language: String = "", publisher: String = "",
                identifier: String = "", published: String = "", description: String = "", tags: [String] = [],
                series: String = "", seriesNumber: String = "", filename: String = "", format: String = "") {
        self.title = title; self.authors = authors; self.language = language; self.publisher = publisher
        self.identifier = identifier; self.published = published; self.description = description; self.tags = tags
        self.series = series; self.seriesNumber = seriesNumber; self.filename = filename; self.format = format
    }
}

/// Form fields AI Fill can propose, in the order they appear in the edit sheet.
public enum AIMetadataField: String, CaseIterable, Sendable {
    case title, authors, language, publisher, identifier, published, description, tags, series, seriesNumber
}

/// Validated fields proposed by the AI. A nil field was not proposed or was unusable.
public struct AIMetadataSuggestion: Sendable, Equatable {
    public var title: String?
    public var authors: [String]?
    public var language: String?
    public var publisher: String?
    public var identifier: String?
    public var published: String?
    public var description: String?
    public var tags: [String]?
    public var series: String?
    public var seriesNumber: Double?
    public init(title: String? = nil, authors: [String]? = nil, language: String? = nil, publisher: String? = nil,
                identifier: String? = nil, published: String? = nil, description: String? = nil, tags: [String]? = nil,
                series: String? = nil, seriesNumber: Double? = nil) {
        self.title = title; self.authors = authors; self.language = language; self.publisher = publisher
        self.identifier = identifier; self.published = published; self.description = description; self.tags = tags
        self.series = series; self.seriesNumber = seriesNumber
    }
    public var isEmpty: Bool {
        title == nil && authors == nil && language == nil && publisher == nil && identifier == nil && published == nil &&
        description == nil && tags == nil && series == nil && seriesNumber == nil
    }

    /// Applies non-empty proposals to a draft. Blank fields are filled first; existing values are only
    /// replaced when `overwrite` is true. Returns the updated draft, how many fields actually changed,
    /// and the proposals that were skipped because the field already had different content.
    public func applying(to current: AIMetadataInput, overwrite: Bool) -> (result: AIMetadataInput, changes: Int, kept: [AIMetadataField]) {
        var result = current
        var changes = 0
        var kept: [AIMetadataField] = []
        func update(_ field: AIMetadataField, _ path: WritableKeyPath<AIMetadataInput, String>, _ proposed: String?) {
            guard let raw = proposed?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return }
            let existing = result[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
            guard existing != raw else { return }
            if !overwrite && !existing.isEmpty { kept.append(field); return }
            result[keyPath: path] = raw
            changes += 1
        }
        func updateList(_ field: AIMetadataField, _ path: WritableKeyPath<AIMetadataInput, [String]>, _ proposed: [String]?) {
            guard let values = proposed?.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).filter({ !$0.isEmpty }), !values.isEmpty else { return }
            let existing = result[keyPath: path].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard existing != values else { return }
            if !overwrite && !existing.isEmpty { kept.append(field); return }
            result[keyPath: path] = values
            changes += 1
        }
        update(.title, \.title, title)
        updateList(.authors, \.authors, authors)
        update(.language, \.language, language)
        update(.publisher, \.publisher, publisher)
        update(.identifier, \.identifier, identifier)
        update(.published, \.published, published)
        update(.description, \.description, description)
        updateList(.tags, \.tags, tags)
        update(.series, \.series, series)
        if let seriesNumber, seriesNumber.isFinite {
            let text = seriesNumber == seriesNumber.rounded() ? String(Int(seriesNumber)) : String(seriesNumber)
            update(.seriesNumber, \.seriesNumber, text)
        }
        return (result, changes, kept)
    }
}

public enum AIMetadataError: Error, LocalizedError, Equatable, Sendable {
    case notConfigured, missingAPIKey, invalidEndpoint, unauthorized, notFound, rateLimited, server(Int), invalidResponse, emptySuggestion

    public var errorDescription: String? {
        switch self {
        case .notConfigured: "Configure an AI endpoint and model first."
        case .missingAPIKey: "Enter an API key in AI settings."
        case .invalidEndpoint: "Enter a valid HTTPS API URL. HTTP is allowed only for localhost."
        case .unauthorized: "The AI service rejected the API key. Check your AI settings."
        case .notFound: "The AI endpoint or model was not found. Check your AI settings."
        case .rateLimited: "The AI service is busy or out of quota. Try again later."
        case .server(let status): "The AI service returned an error (HTTP \(status)). Check your AI settings and try again."
        case .invalidResponse: "The AI service returned an unexpected response. Try again or choose a different model."
        case .emptySuggestion: "The AI response did not contain any usable book details."
        }
    }
}

/// Explicit, bounded AI metadata lookup. Only ``AIMetadataInput`` and the fixed prompt leave the Mac;
/// book bytes and chapter text are never uploaded. Nothing runs until the person chooses AI Fill.
public struct AIMetadataClient: Sendable {
    public init() {}

    static let maximumResponseBytes = 1_000_000
    static let maximumContentCharacters = 200_000

    static let systemPrompt = """
    You help organize an ebook library. You receive the book's current metadata and its file name, not the book's text. \
    Reply with one JSON object and nothing else. Fill every key below that you can answer with reasonable confidence:
    "title" (string, the book's original-language title; do not translate it),
    "authors" (array of author names),
    "language" (ISO 639-1 code such as zh or en),
    "publisher" (string),
    "identifier" (string; the ISBN-10 or ISBN-13 of this book or edition only, digits with optional hyphens. Include this key whenever you know the real ISBN; never guess the digits),
    "published" (string; the publication year or date of this edition, YYYY or YYYY-MM-DD),
    "description" (string; 2 to 4 concise, factual sentences in the book's language introducing the book. Include this key whenever you know the book well enough to describe it, even if the current details already contain a description; write a fresh summary instead of repeating the existing text),
    "tags" (array of 2 to 6 short subject tags in the book's language; include this key whenever you know the book),
    "series" (string; the series, set or multi-volume collection this book belongs to. Include this key whenever the book is part of one, including a multi-volume set such as （共6册）; use the collection's common name),
    "seriesNumber" (number; the book's position in that series or set, when known).
    For the other fields, keep accurate existing values, but correct values that are clearly incomplete or malformed. Do not stop early: always return "description", "tags" and "series" when they apply. Omit a field only when you truly cannot determine it, and never invent facts such as an ISBN or a series that does not exist. No commentary, no markdown fences.
    """

    /// Appended only when the configured endpoint supports DeepSeek's server-side web search.
    static let webSearchInstruction = """
    You can use the deepseek_web_search tool to verify this book. Always use it whenever "identifier" is empty or is not a valid ISBN, and before replacing an existing ISBN, so you can return the real ISBN-10 or ISBN-13 of this exact edition for "identifier". Search by the title, authors, publisher and year. Copy an ISBN exactly as shown in the search results (or the library or publisher record), including its check digit. Prefer an ISBN-13 when the sources show one; if a source shows only an ISBN-10, return that ISBN-10 unchanged. Never convert between ISBN-10 and ISBN-13 yourself and never change a check digit. Do not return an ISBN unless the search results support it.
    """

    public func fill(_ input: AIMetadataInput, configuration: AIMetadataConfiguration) async throws -> AIMetadataSuggestion {
        let request = try Self.makeRequest(input: input, configuration: configuration)
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 45
        sessionConfiguration.timeoutIntervalForResource = 60
        sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: sessionConfiguration, delegate: AIRedirectPolicy(origin: request.url), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIMetadataError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw Self.httpError(status: http.statusCode) }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < Self.maximumResponseBytes else { throw AIMetadataError.invalidResponse }
            data.append(byte)
        }
        Self.traceIfRequested(data)
        return try Self.decodeResponse(data)
    }

    /// Development aid for diagnosing provider replies: when `SMALLIBRE_AI_TRACE` names a file,
    /// the raw HTTP response body is written there. Off unless that environment variable is set;
    /// the request (and therefore the API key) is never written.
    static func traceIfRequested(_ data: Data) {
        guard let path = ProcessInfo.processInfo.environment["SMALLIBRE_AI_TRACE"], !path.isEmpty else { return }
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    static func httpError(status: Int) -> AIMetadataError {
        switch status {
        case 401, 403: .unauthorized
        case 404: .notFound
        case 429: .rateLimited
        default: .server(status)
        }
    }

    static func makeRequest(input: AIMetadataInput, configuration: AIMetadataConfiguration) throws -> URLRequest {
        guard configuration.isConfigured else { throw AIMetadataError.notConfigured }
        guard let url = configuration.chatCompletionsURL else { throw AIMetadataError.invalidEndpoint }
        let key = configuration.apiKey.filter { !$0.isWhitespace && !$0.isNewline }
        if configuration.requiresAPIKey && key.isEmpty { throw AIMetadataError.missingAPIKey }
        let webSearch = configuration.supportsWebSearch
        let system = webSearch ? systemPrompt + "\n" + webSearchInstruction : systemPrompt
        var body: [String: Any] = [
            "model": configuration.trimmedModel,
            "stream": false,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": userPrompt(input)]
            ]
        ]
        if webSearch {
            body["tools"] = [["type": "deepseek_web_search", "name": "deepseek_web_search"]]
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Smallibre/0.5", forHTTPHeaderField: "User-Agent")
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func userPrompt(_ input: AIMetadataInput) -> String {
        func clip(_ value: String, _ limit: Int) -> String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count > limit ? String(trimmed.prefix(limit)) + "…" : trimmed
        }
        func list(_ values: [String], _ limit: Int, _ itemLimit: Int) -> String {
            clip(values.prefix(limit).map { clip($0, itemLimit) }.filter { !$0.isEmpty }.joined(separator: "; "), limit * itemLimit)
        }
        var lines = ["Current book details (empty fields are unknown):"]
        lines.append("Format: " + clip(input.format, 20))
        lines.append("File name: " + clip(input.filename, 220))
        lines.append("Title: " + clip(input.title, 400))
        lines.append("Authors: " + list(input.authors, 20, 120))
        lines.append("Language: " + clip(input.language, 40))
        lines.append("Publisher: " + clip(input.publisher, 200))
        lines.append("Identifier: " + clip(input.identifier, 120))
        lines.append("Published: " + clip(input.published, 60))
        lines.append("Series: " + clip(input.series, 200))
        lines.append("Series number: " + clip(input.seriesNumber, 30))
        lines.append("Tags: " + list(input.tags, 20, 60))
        lines.append("Description: " + clip(input.description, 1500))
        lines.append("Return the JSON object.")
        return lines.joined(separator: "\n")
    }

    static func decodeResponse(_ data: Data) throws -> AIMetadataSuggestion {
        guard data.count <= maximumResponseBytes,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else { throw AIMetadataError.invalidResponse }
        let content: String
        if let text = message["content"] as? String {
            content = text
        } else if let parts = message["content"] as? [[String: Any]] {
            content = parts.compactMap { $0["text"] as? String }.joined()
        } else {
            throw AIMetadataError.invalidResponse
        }
        return try parse(content: content)
    }

    static func parse(content: String) throws -> AIMetadataSuggestion {
        guard content.count <= maximumContentCharacters else { throw AIMetadataError.invalidResponse }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AIMetadataError.invalidResponse }
        guard let object = try jsonObject(in: content) else { throw AIMetadataError.invalidResponse }
        let suggestion = AIMetadataSuggestion(
            title: clippedString(object["title"], 500),
            authors: stringList(object["authors"], limit: 20, itemLimit: 200),
            language: normalizedLanguage(clippedString(object["language"], 40)),
            publisher: clippedString(object["publisher"], 300),
            identifier: normalizedIdentifier(object["identifier"]),
            published: normalizedPublished(publishedText(object["published"])),
            description: clippedString(object["description"], 6000),
            tags: stringList(object["tags"], limit: 12, itemLimit: 60, splitCommas: true),
            series: clippedString(object["series"], 300),
            seriesNumber: seriesNumber(object["seriesNumber"])
        )
        guard !suggestion.isEmpty else { throw AIMetadataError.emptySuggestion }
        return suggestion
    }

    private static func jsonObject(in content: String) throws -> [String: Any]? {
        let characters = Array(content)
        let count = characters.count
        var starts: [Int] = []
        var spans: [(start: Int, end: Int)] = []
        var inString = false, escaped = false
        for index in 0..<count {
            if index % 4096 == 0 { try Task.checkCancellation() }
            let character = characters[index]
            if inString {
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                starts.append(index)
            } else if character == "}" {
                guard let start = starts.popLast() else { continue }
                spans.append((start, index))
            }
        }
        spans.sort { $0.start < $1.start }
        for span in spans {
            try Task.checkCancellation()
            let candidate = String(characters[span.start...span.end])
            if let data = candidate.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return object
            }
        }
        return nil
    }

    private static func clippedString(_ value: Any?, _ limit: Int) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > limit ? String(trimmed.prefix(limit)) : trimmed
    }

    private static func stringList(_ value: Any?, limit: Int, itemLimit: Int, splitCommas: Bool = false) -> [String]? {
        var raw: [String] = []
        if let list = value as? [Any] {
            raw = list.compactMap { $0 as? String }
        } else if let single = value as? String {
            raw = single.components(separatedBy: CharacterSet(charactersIn: splitCommas ? ",，;；\n" : ";；\n"))
        }
        var seen = Set<String>()
        let values = raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { $0.count > itemLimit ? String($0.prefix(itemLimit)) : $0 }
            .filter { seen.insert($0.lowercased()).inserted }
        guard !values.isEmpty else { return nil }
        return Array(values.prefix(limit))
    }

    private static func seriesNumber(_ value: Any?) -> Double? {
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            let result = number.doubleValue
            return result.isFinite && result >= -1000 && result <= 1_000_000 ? result : nil
        }
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let result = Double(trimmed), result.isFinite, result >= -1000, result <= 1_000_000 else { return nil }
            return result
        }
        return nil
    }

    private static func normalizedLanguage(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else { return nil }
        let names: [String: String] = [
            "chinese": "zh", "中文": "zh", "mandarin": "zh", "simplified chinese": "zh-Hans", "traditional chinese": "zh-Hant",
            "english": "en", "french": "fr", "german": "de", "spanish": "es", "italian": "it", "portuguese": "pt",
            "russian": "ru", "japanese": "ja", "korean": "ko", "arabic": "ar", "dutch": "nl", "polish": "pl",
            "swedish": "sv", "turkish": "tr", "vietnamese": "vi", "thai": "th", "indonesian": "id", "hindi": "hi"
        ]
        let code = names[raw] ?? raw.replacingOccurrences(of: "_", with: "-")
        let parts = code.split(separator: "-", omittingEmptySubsequences: false)
        guard let primary = parts.first, (2...3).contains(primary.count), primary.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        for part in parts.dropFirst() {
            guard (1...8).contains(part.count), part.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        }
        let normalized = parts.enumerated().map { index, part -> String in
            let text = String(part)
            if index == 0 { return text.lowercased() }
            if text.count == 4 && text.allSatisfy(\.isLetter) { return text.prefix(1).uppercased() + text.dropFirst().lowercased() }
            if text.count == 2 && text.allSatisfy(\.isLetter) { return text.uppercased() }
            return text
        }.joined(separator: "-")
        return normalized.count <= 35 ? normalized : nil
    }

    /// Chat models often return a year as a JSON number (`2013` or `2013.0`); treat it as text.
    private static func publishedText(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let result = number.doubleValue
        guard result.isFinite, result == result.rounded(), result >= 1000, result <= 9999 else { return nil }
        return String(Int(result))
    }

    /// Accepts a proposal only when it is a complete ISBN-10 or ISBN-13 with a valid check digit
    /// (optionally prefixed with `ISBN` and hyphenated). Returns the digits only, so a stray value
    /// such as `2` or an ASIN can never be written into the ISBN field by the AI.
    private static func normalizedIdentifier(_ value: Any?) -> String? {
        let raw: String
        if let text = value as? String {
            raw = text
        } else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue.isFinite, number.doubleValue == number.doubleValue.rounded() {
            raw = String(number.int64Value)
        } else {
            return nil
        }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for prefix in ["ISBN-13:", "ISBN-10:", "ISBN-13", "ISBN-10", "ISBN:", "ISBN"] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        let chars = Array(text.filter { ($0.isASCII && $0.isNumber) || $0 == "X" })
        if chars.count == 13 {
            guard chars.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            if Self.hasValidISBN13CheckDigit(chars) { return String(chars) }
            // Chat models sometimes keep an ISBN-10's check digit after prepending "978".
            // When the trailing ten digits are a valid ISBN-10, repair the 978 prefix and
            // derive the correct ISBN-13 check digit instead of dropping the proposal.
            let tail = String(chars.suffix(10))
            if String(chars.prefix(3)) == "978", Self.hasValidISBN10CheckDigit(tail) {
                return Self.isbn13(fromISBN10: tail)
            }
            return nil
        }
        if chars.count == 10 {
            let value = String(chars)
            return Self.hasValidISBN10CheckDigit(value) ? value : nil
        }
        return nil
    }

    private static func hasValidISBN13CheckDigit(_ chars: [Character]) -> Bool {
        var sum = 0
        for (index, char) in chars.enumerated() {
            guard let digit = char.wholeNumberValue else { return false }
            sum += (index % 2 == 0 ? 1 : 3) * digit
        }
        return sum % 10 == 0
    }

    private static func hasValidISBN10CheckDigit(_ text: String) -> Bool {
        let chars = Array(text)
        guard chars.count == 10, chars.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        var sum = 0
        for (index, char) in chars.enumerated() {
            let value = char == "X" ? 10 : (char.wholeNumberValue ?? -1)
            guard value >= 0 else { return false }
            sum += (10 - index) * value
        }
        return sum % 11 == 0
    }

    /// Converts a checksum-valid ISBN-10 to its ISBN-13 form (978 prefix plus a fresh check digit).
    private static func isbn13(fromISBN10 text: String) -> String {
        let body = "978" + text.prefix(9)
        var sum = 0
        var digits: [Int] = []
        for (index, char) in body.enumerated() {
            let digit = char.wholeNumberValue ?? 0
            digits.append(digit)
            sum += (index % 2 == 0 ? 1 : 3) * digit
        }
        let check = (10 - sum % 10) % 10
        return body + String(check)
    }

    /// Accepts the shapes chat models commonly produce: `2013`, `2013-12`, `2013-12-01`,
    /// ISO timestamps, `2013/12/1`, `2013.12`, `2013年12月` and `2013年12月1日`.
    /// Returns `YYYY`, `YYYY-MM` or `YYYY-MM-DD`; anything else is rejected.
    private static func normalizedPublished(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        var text = raw
        for (token, replacement) in [("年", "-"), ("月", "-"), ("日", ""), ("号", ""), ("/", "-"), (".", "-"), ("．", "-")] {
            text = text.replacingOccurrences(of: token, with: replacement)
        }
        let parts = text.split(separator: "-", omittingEmptySubsequences: true)
        guard let yearPart = parts.first else { return nil }
        let year = yearPart.prefix(while: \.isNumber)
        guard year.count == 4, let yearNumber = Int(year), yearNumber >= 1000 else { return nil }
        if parts.count == 1 { return String(year) }
        let monthDigits = parts[1].prefix(while: \.isNumber)
        guard (1...2).contains(monthDigits.count), let month = Int(monthDigits), (1...12).contains(month) else { return nil }
        let monthText = String(format: "%02d", month)
        guard parts.count >= 3 else { return "\(year)-\(monthText)" }
        let dayDigits = parts[2].prefix(while: \.isNumber)
        // Trailing words without a day, such as “2013年12月出版”, still describe a valid month.
        if dayDigits.isEmpty { return "\(year)-\(monthText)" }
        guard (1...2).contains(dayDigits.count), let day = Int(dayDigits), (1...31).contains(day) else { return nil }
        return "\(year)-\(monthText)-\(String(format: "%02d", day))"
    }
}

private final class AIRedirectPolicy: NSObject, URLSessionTaskDelegate, Sendable {
    let origin: URL?
    init(origin: URL?) { self.origin = origin }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let target = request.url, let origin else { completionHandler(nil); return }
        let sameOrigin = target.scheme?.lowercased() == origin.scheme?.lowercased()
            && target.host?.lowercased() == origin.host?.lowercased()
            && target.port == origin.port
        completionHandler(sameOrigin ? request : nil)
    }
}
