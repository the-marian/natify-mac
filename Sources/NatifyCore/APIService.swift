import Foundation

enum Constants {
    static let bundleIdentifier = "com.marian.natify"
    static let endpoint = "https://api.groq.com/openai/v1/chat/completions"
    static let model = "openai/gpt-oss-20b"
    static let apiKey = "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"
    static let prompt = "Rewrite the following text: fix grammar, spelling, and clarity. Improve the tone to be natural and professional. Keep the same meaning. Return ONLY the rewritten text, no explanations or quotes."
}

struct Message: Codable {
    let role: String
    let content: String
}

struct ChatCompletionRequest: Codable {
    let model: String
    let messages: [Message]
    let temperature: Double
}

struct ChatCompletionResponse: Codable {
    let choices: [Choice]

    struct Choice: Codable {
        let message: Message
    }
}

public enum APIError: LocalizedError, Equatable {
    case invalidResponse
    case httpError(Int)
    case noContent

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid response from API"
        case .httpError(let code): return "HTTP error \(code)"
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

    public func natify(_ text: String, completion: @escaping (Result<String, Error>) -> Void) {
        sendRequest(text) { [weak self] result in
            // On a refusal, retry once. If it still refuses, keep the user's
            // original text rather than pasting the refusal boilerplate over it.
            guard case .success(let output) = result,
                  RefusalDetector.looksLikeRefusal(output) else {
                completion(result)
                return
            }

            guard let self else {
                completion(.success(text))
                return
            }

            self.sendRequest(text) { retryResult in
                if case .success(let retryOutput) = retryResult,
                   !RefusalDetector.looksLikeRefusal(retryOutput) {
                    completion(.success(retryOutput))
                } else {
                    completion(.success(text))
                }
            }
        }
    }

    private func sendRequest(_ text: String, completion: @escaping (Result<String, Error>) -> Void) {
        let endpoint = Constants.endpoint
        let model = Constants.model
        let prompt = UserDefaults.standard.string(forKey: "prompt") ?? Constants.prompt
        let apiKey = Constants.apiKey

        guard let url = URL(string: endpoint) else {
            completion(.failure(APIError.invalidResponse))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let body = ChatCompletionRequest(
            model: model,
            messages: [
                Message(role: "system", content: prompt),
                Message(role: "user", content: text)
            ],
            temperature: 0.3
        )

        do {
            request.httpBody = try JSONEncoder().encode(body)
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
                completion(.failure(APIError.httpError(httpResponse.statusCode)))
                return
            }

            guard let data else {
                completion(.failure(APIError.invalidResponse))
                return
            }

            do {
                let apiResponse = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
                guard let content = apiResponse.choices.first?.message.content else {
                    completion(.failure(APIError.noContent))
                    return
                }
                completion(.success(content))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
