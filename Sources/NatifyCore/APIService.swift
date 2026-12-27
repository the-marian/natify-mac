import Foundation

enum Constants {
    static let bundleIdentifier = "com.marian.natify"
    /// The Natify backend proxy. It holds the system prompts and the LLM
    /// provider key, picks the prompt from the requested style, and returns the
    /// rewritten text. The app never talks to the LLM provider directly.
    static let endpoint = "https://natify-api.marian.fyi/api/v1/rewrite"
    /// Shared client token the proxy requires (sent as a Bearer token). It only
    /// grants access to the proxy — not the upstream provider key — and can be
    /// rotated server-side without shipping a new build.
    static let authToken = "QSPGH32QkfPVfBrkKKGTTTBjN7Lo4HRwpBiKXFePuKL75NZEKj3wpXXyWZ7S"
}

struct RewriteRequest: Codable {
    let text: String
    let style: String
}

struct RewriteResponse: Codable {
    let text: String?
}

/// The body the backend sends with a non-2xx status.
struct ErrorResponse: Codable {
    let error: String
}

/// A successful rewrite plus the proxy-measured upstream LLM latency, read from
/// the `X-LLM-Latency-Ms` response header (0 if the header is somehow missing).
public struct NatifyResult {
    public let text: String
    public let providerLatencyMs: Double
}

public enum APIError: LocalizedError, Equatable {
    case invalidResponse
    /// A non-2xx status, with the backend's explanation when it sent one.
    case httpError(Int, message: String? = nil)
    case noContent

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid response from API"
        case .httpError(let code, let message):
            guard let message, !message.isEmpty else { return "HTTP error \(code)" }
            return "\(message) (HTTP \(code))"
        case .noContent: return "Empty response from API"
        }
    }
}

public final class APIService {
    public static let shared = APIService()

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Sends the selection and the user's chosen style to the backend and
    /// returns the rewritten text together with the proxy-measured upstream LLM
    /// latency (from the `X-LLM-Latency-Ms` response header, when present).
    /// Refusal handling now lives in the backend, which retries and falls back
    /// to the original on a persistent refusal.
    public func natify(_ text: String, completion: @escaping (Result<NatifyResult, Error>) -> Void) {
        let style = RewriteStyle.current().rawValue

        guard let url = URL(string: Constants.endpoint) else {
            completion(.failure(APIError.invalidResponse))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(Constants.authToken)", forHTTPHeaderField: "Authorization")

        do {
            request.httpBody = try JSONEncoder().encode(RewriteRequest(text: text, style: style))
        } catch {
            completion(.failure(error))
            return
        }

        session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                completion(.failure(APIError.invalidResponse))
                return
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                let message = data.flatMap { try? JSONDecoder().decode(ErrorResponse.self, from: $0) }?.error
                completion(.failure(APIError.httpError(httpResponse.statusCode, message: message)))
                return
            }

            guard let data else {
                completion(.failure(APIError.invalidResponse))
                return
            }

            do {
                let apiResponse = try JSONDecoder().decode(RewriteResponse.self, from: data)
                guard let content = apiResponse.text, !content.isEmpty else {
                    completion(.failure(APIError.noContent))
                    return
                }
                let providerMs = httpResponse
                    .value(forHTTPHeaderField: "X-LLM-Latency-Ms")
                    .flatMap(Double.init) ?? 0
                completion(.success(NatifyResult(text: content, providerLatencyMs: providerMs)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
