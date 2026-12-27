import XCTest
@testable import SmallibreCore

final class AIMetadataTests: XCTestCase {
    func testEndpointResolutionAcceptsBasesAndFullEndpoints() {
        XCTAssertEqual(AIMetadataConfiguration.resolve("https://api.openai.com/v1")?.absoluteString,
                       "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(AIMetadataConfiguration.resolve("api.openai.com/v1/")?.absoluteString,
                       "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(AIMetadataConfiguration.resolve("https://api.openai.com/v1/chat/completions")?.absoluteString,
                       "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(AIMetadataConfiguration.resolve("https://api.openai.com/v1/chat/completions/")?.absoluteString,
                       "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(AIMetadataConfiguration.resolve("http://localhost:11434/v1")?.absoluteString,
                       "http://localhost:11434/v1/chat/completions")
        XCTAssertEqual(AIMetadataConfiguration.resolve("http://127.0.0.1:1234/v1")?.absoluteString,
                       "http://127.0.0.1:1234/v1/chat/completions")
        XCTAssertNil(AIMetadataConfiguration.resolve(""))
        XCTAssertNil(AIMetadataConfiguration.resolve("http://api.openai.com/v1"))
        XCTAssertNil(AIMetadataConfiguration.resolve("ftp://api.openai.com/v1"))
        XCTAssertNil(AIMetadataConfiguration.resolve("https://api.openai.com/v1?key=1"))
        XCTAssertNil(AIMetadataConfiguration.resolve("https://user:pass@api.openai.com/v1"))
        XCTAssertNil(AIMetadataConfiguration.resolve("https://api.openai.com/v1#fragment"))
    }

    func testConfigurationRequiresEndpointAndModel() {
        XCTAssertFalse(AIMetadataConfiguration().isConfigured)
        XCTAssertFalse(AIMetadataConfiguration(endpoint: "https://api.openai.com/v1", model: "  ").isConfigured)
        XCTAssertFalse(AIMetadataConfiguration(endpoint: "  ", model: "model").isConfigured)
        XCTAssertTrue(AIMetadataConfiguration(endpoint: "https://api.openai.com/v1", model: "model").isConfigured)
        let remote = AIMetadataConfiguration(endpoint: "https://api.deepseek.com", model: "deepseek-chat")
        XCTAssertTrue(remote.requiresAPIKey)
        XCTAssertFalse(remote.hasAPIKey)
        let local = AIMetadataConfiguration(endpoint: "http://localhost:11434/v1", model: "local")
        XCTAssertFalse(local.requiresAPIKey)
    }

    func testRequestContainsModelMessagesAndTrimmedKey() throws {
        let input = AIMetadataInput(title: "Example", authors: ["A. Writer"], language: "zh", publisher: "Press",
                                    published: "2013-12-01T06:00:00+00:00", description: "A summary",
                                    tags: ["history"], series: "Series", seriesNumber: "2",
                                    filename: "example.epub", format: "EPUB")
        let configuration = AIMetadataConfiguration(endpoint: "https://example.com/v1", model: "model-x", apiKey: " sk-test\n123 ")
        let request = try AIMetadataClient.makeRequest(input: input, configuration: configuration)
        XCTAssertEqual(request.url?.absoluteString, "https://example.com/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test123")
        let data = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "model-x")
        XCTAssertEqual(body["stream"] as? Bool, false)
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages.first?["role"], "system")
        XCTAssertEqual(messages.last?["role"], "user")
        let prompt = messages.last?["content"] ?? ""
        XCTAssertTrue(prompt.contains("Title: Example"))
        XCTAssertTrue(prompt.contains("Authors: A. Writer"))
        XCTAssertTrue(prompt.contains("File name: example.epub"))
        XCTAssertTrue(prompt.contains("Published: 2013-12-01T06:00:00+00:00"))
        XCTAssertTrue(prompt.contains("Series number: 2"))
    }

    func testRequestOmitsAuthorizationForLocalModelsAndBoundsPrompt() throws {
        let long = String(repeating: "word ", count: 3_000)
        let input = AIMetadataInput(title: long, description: long, filename: long, format: "EPUB")
        let configuration = AIMetadataConfiguration(endpoint: "http://localhost:11434/v1", model: "local", apiKey: "")
        let request = try AIMetadataClient.makeRequest(input: input, configuration: configuration)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let data = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        let prompt = messages.last?["content"] ?? ""
        XCTAssertLessThan(prompt.count, 4_000)
        XCTAssertFalse(prompt.contains(String(repeating: "word ", count: 400)))
    }

    func testDeepSeekRequestsEnableWebSearchForISBNLookup() throws {
        let input = AIMetadataInput(title: "毛泽东传", authors: ["逄先知", "金冲及"], publisher: "中央文献出版社",
                                    identifier: "1", published: "1996", filename: "book.epub", format: "EPUB")
        let configuration = AIMetadataConfiguration(endpoint: "https://api.deepseek.com", model: "deepseek-chat", apiKey: "sk-test")
        XCTAssertTrue(configuration.supportsWebSearch)
        let request = try AIMetadataClient.makeRequest(input: input, configuration: configuration)
        let data = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let tools = try XCTUnwrap(body["tools"] as? [[String: String]])
        XCTAssertEqual(tools.count, 1)
        XCTAssertEqual(tools.first?["type"], "deepseek_web_search")
        XCTAssertEqual(tools.first?["name"], "deepseek_web_search")
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        let system = messages.first?["content"] ?? ""
        XCTAssertTrue(system.contains("deepseek_web_search"))
        XCTAssertTrue(system.contains("before replacing an existing ISBN"))
        let user = messages.last?["content"] ?? ""
        XCTAssertTrue(user.contains("Identifier: 1"))

        let other = AIMetadataConfiguration(endpoint: "https://example.com/v1", model: "model-x", apiKey: "sk-test")
        XCTAssertFalse(other.supportsWebSearch)
        let otherRequest = try AIMetadataClient.makeRequest(input: input, configuration: other)
        let otherBody = try XCTUnwrap(JSONSerialization.jsonObject(with: otherRequest.httpBody ?? Data()) as? [String: Any])
        XCTAssertNil(otherBody["tools"])
        let otherMessages = try XCTUnwrap(otherBody["messages"] as? [[String: String]])
        XCTAssertFalse((otherMessages.first?["content"] ?? "").contains("deepseek_web_search"))
        XCTAssertFalse(AIMetadataConfiguration(endpoint: "https://api.deepseek.com.example.org", model: "m", apiKey: "k").supportsWebSearch)
    }

    func testDeepSeekWebSearchResponseReplacesInvalidIdentifier() throws {
        let content = """
        {"title":"毛泽东传","authors":["逄先知","金冲及"],"identifier":"7-5073-0331-4","published":"1996"}
        """
        let payload: [String: Any] = ["choices": [["message": [
            "role": "assistant", "content": content,
            "server_tool_calls": [["index": 0, "calls": [["type": "deepseek_web_search", "status": "completed"]]]]
        ]]]]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let suggestion = try AIMetadataClient.decodeResponse(data)
        XCTAssertEqual(suggestion.identifier, "7507303314")
        let current = AIMetadataInput(title: "毛泽东传", identifier: "1")
        let replaced = suggestion.applying(to: current, overwrite: true)
        XCTAssertEqual(replaced.result.identifier, "7507303314")
        let repaired = try AIMetadataClient.parse(content: "{\"title\":\"毛泽东传\",\"identifier\":\"978-7-5073-0331-4\"}")
        XCTAssertEqual(repaired.identifier, "9787507303315")
        let invalid = try AIMetadataClient.parse(content: "{\"title\":\"Book\",\"identifier\":\"978-7-5073-0999-2\"}")
        XCTAssertNil(invalid.identifier)
    }

    func testRequestRejectsUnconfiguredAndInvalidEndpoints() {
        let input = AIMetadataInput(title: "Example")
        XCTAssertThrowsError(try AIMetadataClient.makeRequest(input: input, configuration: .init(endpoint: "https://example.com/v1", model: ""))) {
            XCTAssertEqual($0 as? AIMetadataError, .notConfigured)
        }
        XCTAssertThrowsError(try AIMetadataClient.makeRequest(input: input, configuration: .init(endpoint: "http://example.com/v1", model: "m"))) {
            XCTAssertEqual($0 as? AIMetadataError, .invalidEndpoint)
        }
        XCTAssertThrowsError(try AIMetadataClient.makeRequest(input: input, configuration: .init(endpoint: "https://example.com/v1", model: "m"))) {
            XCTAssertEqual($0 as? AIMetadataError, .missingAPIKey)
        }
        XCTAssertThrowsError(try AIMetadataClient.makeRequest(input: input, configuration: .init(endpoint: "https://example.com/v1", model: "m", apiKey: "  "))) {
            XCTAssertEqual($0 as? AIMetadataError, .missingAPIKey)
        }
    }

    func testDecodeResponseParsesFencedContentAndNormalizesFields() throws {
        let content = """
        Here is the metadata:
        ```json
        {"title":"Example","authors":["A. Writer","A. Writer","","B. Writer"],"language":"Chinese","publisher":"Press",
         "identifier":"","published":"2013-12-01T06:00:00+00:00","description":"Summary",
         "tags":["History","history","Biography"],"series":"Series","seriesNumber":"2.5"}
        ```
        """
        let payload: [String: Any] = ["choices": [["message": ["role": "assistant", "content": content]]]]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let suggestion = try AIMetadataClient.decodeResponse(data)
        XCTAssertEqual(suggestion.title, "Example")
        XCTAssertEqual(suggestion.authors, ["A. Writer", "B. Writer"])
        XCTAssertEqual(suggestion.language, "zh")
        XCTAssertEqual(suggestion.publisher, "Press")
        XCTAssertNil(suggestion.identifier)
        XCTAssertEqual(suggestion.published, "2013-12-01")
        XCTAssertEqual(suggestion.description, "Summary")
        XCTAssertEqual(suggestion.tags, ["History", "Biography"])
        XCTAssertEqual(suggestion.series, "Series")
        XCTAssertEqual(suggestion.seriesNumber, 2.5)
    }

    func testDecodeResponseAcceptsContentPartsAndIgnoresUnusableValues() throws {
        let payload: [String: Any] = ["choices": [["message": [
            "content": [["type": "text", "text": "{\"title\":\"Book\",\"language\":\"en-US\","],
                        ["type": "text", "text": "\"published\":\"2013-13\",\"seriesNumber\":true,\"tags\":[{\"bad\":1}],\"publisher\":\"  \"}"]]
        ]]]]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let suggestion = try AIMetadataClient.decodeResponse(data)
        XCTAssertEqual(suggestion.title, "Book")
        XCTAssertEqual(suggestion.language, "en-US")
        XCTAssertNil(suggestion.published)
        XCTAssertNil(suggestion.seriesNumber)
        XCTAssertNil(suggestion.tags)
        XCTAssertNil(suggestion.publisher)
    }

    func testParseRejectsInvalidOrEmptySuggestions() {
        XCTAssertThrowsError(try AIMetadataClient.parse(content: "not json")) {
            XCTAssertEqual($0 as? AIMetadataError, .invalidResponse)
        }
        XCTAssertThrowsError(try AIMetadataClient.parse(content: "")) {
            XCTAssertEqual($0 as? AIMetadataError, .invalidResponse)
        }
        XCTAssertThrowsError(try AIMetadataClient.parse(content: "{\"unknown\":1}")) {
            XCTAssertEqual($0 as? AIMetadataError, .emptySuggestion)
        }
        XCTAssertThrowsError(try AIMetadataClient.parse(content: "{\"published\":\"not-a-date\"}")) {
            XCTAssertEqual($0 as? AIMetadataError, .emptySuggestion)
        }
        XCTAssertThrowsError(try AIMetadataClient.decodeResponse(Data("{}".utf8))) {
            XCTAssertEqual($0 as? AIMetadataError, .invalidResponse)
        }
        let oversized = Data(repeating: 32, count: AIMetadataClient.maximumResponseBytes + 1)
        XCTAssertThrowsError(try AIMetadataClient.decodeResponse(oversized)) {
            XCTAssertEqual($0 as? AIMetadataError, .invalidResponse)
        }
    }

    func testHTTPStatusMapping() {
        XCTAssertEqual(AIMetadataClient.httpError(status: 401), .unauthorized)
        XCTAssertEqual(AIMetadataClient.httpError(status: 403), .unauthorized)
        XCTAssertEqual(AIMetadataClient.httpError(status: 404), .notFound)
        XCTAssertEqual(AIMetadataClient.httpError(status: 429), .rateLimited)
        XCTAssertEqual(AIMetadataClient.httpError(status: 500), .server(500))
    }

    func testApplyingFillsBlankFieldsAndOverwriteReplacesExisting() {
        let current = AIMetadataInput(title: "Old", authors: ["Keep"], language: "", publisher: "", identifier: "",
                                      published: "", description: "", tags: [], series: "", seriesNumber: "",
                                      filename: "f.epub", format: "EPUB")
        let suggestion = AIMetadataSuggestion(title: "New", authors: ["AI Author"], language: "zh", publisher: "Press",
                                              identifier: "ISBN", published: "2001", description: "Desc",
                                              tags: ["History", "Politics"], series: "S", seriesNumber: 2)
        let filled = suggestion.applying(to: current, overwrite: false)
        XCTAssertEqual(filled.result.title, "Old")
        XCTAssertEqual(filled.result.authors, ["Keep"])
        XCTAssertEqual(filled.result.language, "zh")
        XCTAssertEqual(filled.result.publisher, "Press")
        XCTAssertEqual(filled.result.identifier, "ISBN")
        XCTAssertEqual(filled.result.published, "2001")
        XCTAssertEqual(filled.result.description, "Desc")
        XCTAssertEqual(filled.result.tags, ["History", "Politics"])
        XCTAssertEqual(filled.result.series, "S")
        XCTAssertEqual(filled.result.seriesNumber, "2")
        XCTAssertEqual(filled.changes, 8)
        XCTAssertEqual(filled.kept, [.title, .authors])

        let replaced = suggestion.applying(to: current, overwrite: true)
        XCTAssertEqual(replaced.result.title, "New")
        XCTAssertEqual(replaced.result.authors, ["AI Author"])
        XCTAssertEqual(replaced.result.filename, "f.epub")
        XCTAssertEqual(replaced.result.format, "EPUB")
        XCTAssertEqual(replaced.changes, 10)
        XCTAssertTrue(replaced.kept.isEmpty)

        let unchanged = AIMetadataSuggestion(title: "Old", authors: ["Keep"])
            .applying(to: current, overwrite: true)
        XCTAssertEqual(unchanged.changes, 0)
        XCTAssertTrue(unchanged.kept.isEmpty)
        XCTAssertEqual(unchanged.result.filename, "f.epub")
    }

    func testFillEmptyKeepsExistingDescriptionAndReportsIt() {
        let current = AIMetadataInput(title: "毛泽东传(共6册)", authors: ["中央文献研究室"], language: "zh", publisher: "中央文献出版社",
                                      identifier: "B016UPMOIV", published: "2013-12-01T06:00:00+00:00",
                                      description: "旧的简介", tags: [], series: "毛泽东系列", seriesNumber: "", filename: "book.epub", format: "EPUB")
        let suggestion = AIMetadataSuggestion(title: "毛泽东传(共6册)", authors: ["中央文献研究室"], language: "zh", publisher: "中央文献出版社",
                                              identifier: "B016UPMOIV", published: "2013-12", description: "新的简介",
                                              tags: ["历史", "传记"], series: "毛泽东系列", seriesNumber: 1)
        // Fill Empty Fields fills blank tags and series number, keeps the existing description and date, and reports what was kept.
        let filled = suggestion.applying(to: current, overwrite: false)
        XCTAssertEqual(filled.result.description, "旧的简介")
        XCTAssertEqual(filled.result.published, "2013-12-01T06:00:00+00:00")
        XCTAssertEqual(filled.result.tags, ["历史", "传记"])
        XCTAssertEqual(filled.result.seriesNumber, "1")
        XCTAssertEqual(filled.changes, 2)
        XCTAssertEqual(filled.kept, [.published, .description])
        // Replace All Fields applies the same proposals, description included.
        let replaced = suggestion.applying(to: current, overwrite: true)
        XCTAssertEqual(replaced.result.description, "新的简介")
        XCTAssertEqual(replaced.result.published, "2013-12")
        XCTAssertEqual(replaced.result.tags, ["历史", "传记"])
        XCTAssertEqual(replaced.result.seriesNumber, "1")
        XCTAssertEqual(replaced.changes, 4)
        XCTAssertTrue(replaced.kept.isEmpty)
    }

    func testSystemPromptAsksForDescriptionEvenWhenOneExists() {
        XCTAssertTrue(AIMetadataClient.systemPrompt.contains("\"description\""))
        XCTAssertTrue(AIMetadataClient.systemPrompt.contains("even if the current details already contain a description"))
    }

    func testJSONExtractionHandlesUnbalancedAndQuotedBraces() throws {
        let quoted = try AIMetadataClient.parse(content: "Here: {\"title\":\"A } B\",\"authors\":[\"A\"],\"tags\":[\"t\"]} trailing")
        XCTAssertEqual(quoted.title, "A } B")
        let unbalanced = try AIMetadataClient.parse(content: "prefix { unclosed {\"title\":\"Found\",\"authors\":[\"A\"],\"tags\":[\"t\"]} trailing {{")
        XCTAssertEqual(unbalanced.title, "Found")
        XCTAssertThrowsError(try AIMetadataClient.parse(content: "prefix {{ no object here"))
    }

    func testIdentifierAcceptsOnlyChecksumValidISBNs() throws {
        let cases: [(String, String?)] = [
            ("\"identifier\": \"9780306406157\"", "9780306406157"),
            ("\"identifier\": \"978-0-306-40615-7\"", "9780306406157"),
            // A model sometimes prefixes 978 to a valid ISBN-10 without recomputing its check digit.
            ("\"identifier\": \"9780306406152\"", "9780306406157"),
            ("\"identifier\": \"978-7-5073-0331-4\"", "9787507303315"),
            ("\"identifier\": \"ISBN 978-0-306-40615-7\"", "9780306406157"),
            ("\"identifier\": \"ISBN-13: 978-0-306-40615-7\"", "9780306406157"),
            ("\"identifier\": 9780306406157", "9780306406157"),
            ("\"identifier\": \"0306406152\"", "0306406152"),
            ("\"identifier\": \"0-306-40615-2\"", "0306406152"),
            ("\"identifier\": \"ISBN-10: 0-8044-2957-X\"", "080442957X"),
            ("\"identifier\": \"0-306-40615-X\"", nil),
            ("\"identifier\": \"2\"", nil),
            ("\"identifier\": \"1\"", nil),
            ("\"identifier\": \"ISBN\"", nil),
            ("\"identifier\": \"B016UPMOIV\"", nil),
            ("\"identifier\": \"9780306406158\"", nil),
            ("\"identifier\": \"0306406153\"", nil),
            ("\"identifier\": \"978030640615\"", nil),
            ("\"identifier\": true", nil)
        ]
        for (field, expected) in cases {
            let suggestion = try AIMetadataClient.parse(content: "{\"title\":\"Book\",\(field)}")
            XCTAssertEqual(suggestion.identifier, expected, field)
        }
        // ISO 2108 example ISBN-10 with X check digit (0-8044-2957-X).
        XCTAssertEqual(try AIMetadataClient.parse(content: "{\"title\":\"Book\",\"identifier\":\"0-8044-2957-X\"}").identifier, "080442957X")
    }

    func testPublishedAcceptsNumericYearAndCommonDateFormats() throws {
        let cases: [(String, String?)] = [
            ("\"published\": 2013", "2013"),
            ("\"published\": 2013.0", "2013"),
            ("\"published\": \"2013\"", "2013"),
            ("\"published\": \"2013-12\"", "2013-12"),
            ("\"published\": \"2013-12-1\"", "2013-12-01"),
            ("\"published\": \"2013-12-01T06:00:00+00:00\"", "2013-12-01"),
            ("\"published\": \"2013/12/1\"", "2013-12-01"),
            ("\"published\": \"2013.12\"", "2013-12"),
            ("\"published\": \"2013年12月\"", "2013-12"),
            ("\"published\": \"2013年12月1日\"", "2013-12-01"),
            ("\"published\": \"2013年12月出版\"", "2013-12"),
            ("\"published\": \"2013-13\"", nil),
            ("\"published\": \"2013-12-32\"", nil),
            ("\"published\": \"December 2013\"", nil),
            ("\"published\": true", nil),
            ("\"published\": 12", nil)
        ]
        for (field, expected) in cases {
            let suggestion = try AIMetadataClient.parse(content: "{\"title\":\"Book\",\(field)}")
            XCTAssertEqual(suggestion.published, expected, field)
        }
    }
}
