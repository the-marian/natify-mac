import Testing
import Foundation
@testable import NatifyCore

@Suite("APIService", .serialized)
struct APIServiceTests {
    /// Bridges the callback-based `natify` into async for `await`-style tests.
    private func natify(_ service: APIService, _ text: String) async -> Result<String, Error> {
        await withCheckedContinuation { continuation in
            service.natify(text) { continuation.resume(returning: $0) }
        }
    }

    private func okResponse(_ json: String, status: Int = 200) -> (URLRequest) throws -> (HTTPURLResponse, Data) {
        { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                           httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }
    }

    @Test("A 2xx response yields the first choice's content")
    func successReturnsContent() async {
        MockURLProtocol.handler = okResponse(#"""
        {"choices":[{"message":{"role":"assistant","content":"rewritten text"}}]}
        """#)
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        #expect((try? result.get()) == "rewritten text")
    }

    @Test("A non-2xx status maps to APIError.httpError with the code")
    func httpErrorMapped() async {
        MockURLProtocol.handler = okResponse("{}", status: 503)
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        guard case .failure(let error) = result else {
            Issue.record("expected failure, got \(result)")
            return
        }
        #expect(error as? APIError == .httpError(503))
    }

    @Test("Empty choices array maps to APIError.noContent")
    func emptyChoicesIsNoContent() async {
        MockURLProtocol.handler = okResponse(#"{"choices":[]}"#)
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        guard case .failure(let error) = result else {
            Issue.record("expected failure, got \(result)")
            return
        }
        #expect(error as? APIError == .noContent)
    }

    @Test("Malformed JSON surfaces as a decode failure")
    func malformedJSONFails() async {
        MockURLProtocol.handler = okResponse("not json at all")
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        if case .success = result {
            Issue.record("expected a decode failure, got success")
        }
    }

    @Test("A transport error is propagated to the caller")
    func transportErrorPropagated() async {
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        guard case .failure(let error) = result else {
            Issue.record("expected failure, got \(result)")
            return
        }
        #expect((error as? URLError)?.code == .notConnectedToInternet)
    }

    @Test("A refusal is retried once, and the retry's content is used when it succeeds")
    func refusalRetriesAndUsesGoodOutput() async {
        nonisolated(unsafe) var calls = 0
        MockURLProtocol.handler = { request in
            calls += 1
            let content = calls == 1 ? "I'm sorry, but I can't comply with that." : "rewritten text"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            let body = #"{"choices":[{"message":{"role":"assistant","content":"\#(content)"}}]}"#
            return (response, Data(body.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "original input")

        #expect(calls == 2)
        #expect((try? result.get()) == "rewritten text")
    }

    @Test("A persistent refusal falls back to the original text after one retry")
    func persistentRefusalReturnsOriginal() async {
        nonisolated(unsafe) var calls = 0
        MockURLProtocol.handler = { request in
            calls += 1
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            let body = #"{"choices":[{"message":{"role":"assistant","content":"I'm sorry, but I can't comply."}}]}"#
            return (response, Data(body.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "original input")

        #expect(calls == 2) // one retry only, no more
        #expect((try? result.get()) == "original input")
    }

    @Test("A non-refusal response is returned without any retry")
    func goodOutputDoesNotRetry() async {
        nonisolated(unsafe) var calls = 0
        MockURLProtocol.handler = { request in
            calls += 1
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            let body = #"{"choices":[{"message":{"role":"assistant","content":"rewritten text"}}]}"#
            return (response, Data(body.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        #expect(calls == 1)
        #expect((try? result.get()) == "rewritten text")
    }

    @Test("The outgoing request has the right URL, method, headers, and body shape")
    func requestIsWellFormed() async throws {
        // Capture the request the service sends.
        nonisolated(unsafe) var captured: URLRequest?
        MockURLProtocol.handler = { request in
            captured = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            let body = #"{"choices":[{"message":{"role":"assistant","content":"ok"}}]}"#
            return (response, Data(body.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        _ = await natify(service, "please rewrite me")

        let request = try #require(captured)
        #expect(request.url?.absoluteString == Constants.endpoint)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(Constants.apiKey)")

        let json = try JSONSerialization.jsonObject(with: MockURLProtocol.body(of: request)) as? [String: Any]
        #expect(json?["model"] as? String == Constants.model)
        #expect(json?["temperature"] as? Double == 0.3)

        let messages = json?["messages"] as? [[String: String]]
        #expect(messages?.count == 2)
        #expect(messages?[0]["role"] == "system")          // system prompt present
        #expect(messages?[1]["role"] == "user")
        #expect(messages?[1]["content"] == "please rewrite me") // user message is the input verbatim
    }

    /// Captures the system prompt the service sends with the current defaults.
    private func capturedSystemPrompt() async throws -> String {
        nonisolated(unsafe) var captured: URLRequest?
        MockURLProtocol.handler = { request in
            captured = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            let body = #"{"choices":[{"message":{"role":"assistant","content":"ok"}}]}"#
            return (response, Data(body.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        _ = await natify(service, "input")

        let request = try #require(captured)
        let json = try JSONSerialization.jsonObject(with: MockURLProtocol.body(of: request)) as? [String: Any]
        let messages = try #require(json?["messages"] as? [[String: String]])
        return try #require(messages.first?["content"])
    }

    @Test("The system prompt follows the selected rewrite style")
    func systemPromptFollowsSelectedStyle() async throws {
        let defaults = UserDefaults.standard
        defaults.set(RewriteStyle.professional.rawValue, forKey: RewriteStyle.defaultsKey)
        defer { defaults.removeObject(forKey: RewriteStyle.defaultsKey) }

        let prompt = try await capturedSystemPrompt()
        #expect(prompt == RewriteStyle.professional.defaultPrompt)
    }

    @Test("A customized prompt for the selected style overrides its default")
    func customizedStylePromptIsSent() async throws {
        let defaults = UserDefaults.standard
        defaults.set(RewriteStyle.natify.rawValue, forKey: RewriteStyle.defaultsKey)
        defaults.set("my custom natify rules", forKey: RewriteStyle.natify.promptKey)
        defer {
            defaults.removeObject(forKey: RewriteStyle.defaultsKey)
            defaults.removeObject(forKey: RewriteStyle.natify.promptKey)
        }

        let prompt = try await capturedSystemPrompt()
        #expect(prompt == "my custom natify rules")
    }
}
