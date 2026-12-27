import Testing
import Foundation
@testable import NatifyCore

@Suite("APIService", .serialized)
struct APIServiceTests {
    /// Bridges the callback-based `natify` into async, projecting just the text
    /// so the result-shape assertions stay focused on the success/failure path.
    private func natify(_ service: APIService, _ text: String) async -> Result<String, Error> {
        await natifyResult(service, text).map(\.text)
    }

    /// Same bridge, but keeps the full `NatifyResult` (text + provider latency).
    private func natifyResult(_ service: APIService, _ text: String) async -> Result<NatifyResult, Error> {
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

    @Test("A 2xx response yields the backend's rewritten text")
    func successReturnsContent() async {
        MockURLProtocol.handler = okResponse(#"{"text":"rewritten text"}"#)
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
        #expect(error.localizedDescription == "HTTP error 503")
    }

    @Test("The backend's error message is shown together with the status")
    func backendErrorMessageShown() async {
        MockURLProtocol.handler = okResponse(#"{"error":"LLM provider rejected the API key"}"#, status: 502)
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natify(service, "input")

        guard case .failure(let error) = result else {
            Issue.record("expected failure, got \(result)")
            return
        }
        #expect(error as? APIError == .httpError(502, message: "LLM provider rejected the API key"))
        #expect(error.localizedDescription == "LLM provider rejected the API key (HTTP 502)")
    }

    @Test("A missing or empty text field maps to APIError.noContent")
    func emptyTextIsNoContent() async {
        MockURLProtocol.handler = okResponse(#"{"text":""}"#)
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

    @Test("The outgoing request targets the proxy with the right method, headers, and body")
    func requestIsWellFormed() async throws {
        nonisolated(unsafe) var captured: URLRequest?
        MockURLProtocol.handler = { request in
            captured = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"text":"ok"}"#.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        _ = await natify(service, "please rewrite me")

        let request = try #require(captured)
        #expect(request.url?.absoluteString == Constants.endpoint)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(Constants.authToken)")

        let json = try JSONSerialization.jsonObject(with: MockURLProtocol.body(of: request)) as? [String: Any]
        #expect(json?["text"] as? String == "please rewrite me")
        #expect(json?["style"] as? String != nil)
    }

    @Test("The X-LLM-Latency-Ms header is parsed into providerLatencyMs")
    func providerLatencyParsedFromHeader() async throws {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                           headerFields: ["X-LLM-Latency-Ms": "487"])!
            return (response, Data(#"{"text":"ok"}"#.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natifyResult(service, "input")

        #expect((try? result.get())?.providerLatencyMs == 487)
    }

    @Test("A missing latency header defaults providerLatencyMs to 0")
    func providerLatencyDefaultsToZeroWhenHeaderAbsent() async throws {
        MockURLProtocol.handler = okResponse(#"{"text":"ok"}"#)
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        let result = await natifyResult(service, "input")

        #expect((try? result.get())?.providerLatencyMs == 0)
    }

    @Test("The request carries the selected rewrite style")
    func requestCarriesSelectedStyle() async throws {
        let defaults = UserDefaults.standard
        defaults.set(RewriteStyle.professional.rawValue, forKey: RewriteStyle.defaultsKey)
        defer { defaults.removeObject(forKey: RewriteStyle.defaultsKey) }

        nonisolated(unsafe) var captured: URLRequest?
        MockURLProtocol.handler = { request in
            captured = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"text":"ok"}"#.utf8))
        }
        defer { MockURLProtocol.handler = nil }

        let service = APIService(session: MockURLProtocol.makeSession())
        _ = await natify(service, "input")

        let request = try #require(captured)
        let json = try JSONSerialization.jsonObject(with: MockURLProtocol.body(of: request)) as? [String: Any]
        #expect(json?["style"] as? String == RewriteStyle.professional.rawValue)
    }
}
