#if DEBUG
import Foundation

/// Stands in for Claude and the food databases in tests, so nothing goes out to the internet and nobody pays for it. Unit
/// tests put in their own `answer`; UI tests pick one with `-dbgClaude good` (or slow, cut, declined, busy, offline).
final class FakeClaude: URLProtocol {
    struct Reply {
        var status = 200
        var body = Data()
        var wait: TimeInterval = 0
        var failure: URLError.Code?

        /// What the Messages API sends for this text. The thinking comes first, in a block of its own.
        static func text(_ text: String, stop: String = "end_turn", wait: TimeInterval = 0) -> Reply {
            var blocks: [[String: Any]] = [["type": "thinking", "thinking": "", "signature": "c2lnbmF0dXJl"]]
            if !text.isEmpty { blocks.append(["type": "text", "text": text]) }
            return json(["id": "msg_test", "type": "message", "role": "assistant", "content": blocks, "stop_reason": stop], wait: wait)
        }

        static func json(_ object: [String: Any], status: Int = 200, wait: TimeInterval = 0) -> Reply {
            Reply(status: status, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), wait: wait)
        }

        static func error(_ status: Int, _ type: String, _ message: String) -> Reply {
            json(["type": "error", "error": ["type": type, "message": message]], status: status)
        }
    }

    /// Gets each request with its JSON, away from the main thread. Nothing is faked while it's nil.
    static var answer: ((URLRequest, [String: Any]) -> Reply)? {
        didSet {
            if answer != nil { URLProtocol.registerClass(FakeClaude.self) } else { URLProtocol.unregisterClass(FakeClaude.self) }
        }
    }

    static var isOn: Bool { answer != nil }

    private static let hosts = ["api.anthropic.com", "api.nal.usda.gov", "world.openfoodfacts.org"]
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { isOn && hosts.contains(request.url?.host ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let json = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any] ?? [:]
        let reply = Self.answer?(request, json) ?? Reply(failure: .notConnectedToInternet)
        DispatchQueue.global().asyncAfter(deadline: .now() + reply.wait) { [self] in
            guard !stopped else { return }
            if let failure = reply.failure {
                client?.urlProtocol(self, didFailWithError: URLError(failure))
                return
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() { stopped = true }

    /// By the time a request gets here, its body is a stream.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), chunk = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = stream.read(&chunk, maxLength: chunk.count)
            guard n > 0 else { return data }
            data.append(chunk, count: n)
        }
    }

    // MARK: Answers for UI tests

    /// Turns on the answers picked with `-dbgClaude`, if any.
    static func startFromLaunchArguments() {
        guard let kind = UserDefaults.standard.string(forKey: "dbgClaude") else { return }
        answer = { request, json in
            guard request.url?.host == "api.anthropic.com" else { return .json(["status": 0, "foods": [Any]()]) }
            return switch kind {
            case "slow": .text(sample(for: question(in: json)), wait: 5)
            case "cut": .text("", stop: "max_tokens")
            case "declined": .text("", stop: "refusal")
            case "busy": .error(529, "overloaded_error", "Overloaded")
            case "offline": Reply(failure: .notConnectedToInternet)
            default: .text(sample(for: question(in: json)), wait: 0.3)
            }
        }
    }

    /// The text of the last message in a request.
    static func question(in json: [String: Any]) -> String {
        let last = (json["messages"] as? [[String: Any]])?.last?["content"]
        if let text = last as? String { return text }
        return (last as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    /// A good answer to each thing the app asks.
    static func sample(for question: String) -> String {
        if question.contains("nutrition estimator") {
            return """
            Here it is:
            {"meal_name": "Chicken and rice bowl", "items": [
              {"name": "Chicken thigh", "grams": 200, "calories": 420, "protein_g": 48, "carbs_g": 0, "fat_g": 24, "usda_query": "chicken thigh cooked"},
              {"name": "White rice", "grams": 300, "calories": 390, "protein_g": 8, "carbs_g": 85, "fat_g": 1, "usda_query": "rice white cooked"}
            ], "notes": "Assumed two cups of rice."}
            """
        }
        if question.contains("Pick the best training plan") {
            return "{\"plan\": \"\(PlanLibrary.all.last?.id ?? "")\", \"why\": \"It fits the days you train. You can keep it up.\"}"
        }
        if question.contains("A gym app shows a 3D person") { return "{\"like\": \"goblet squat\", \"muscles\": [\"Quads\", \"Glutes\"]}" }
        if question.contains("form tips") { return "## Do this\n- Brace before you lift\n- Move slowly\n\n## Avoid\n- Holding your breath" }
        if question.contains("lean bulk") { return "- **Greek yogurt and granola**: 420 kcal, 28 g protein, no cooking" }
        return "**Good week.** Add 5 lb to your first press and keep the rest the same."
    }
}
#endif
