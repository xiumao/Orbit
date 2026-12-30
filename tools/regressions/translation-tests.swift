import Foundation

extension String {
    var loc: String { self }
    func loc(_ arguments: CVarArg...) -> String { String(format: self, arguments: arguments) }
}

private final class TranslationStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        let primary = query.contains { $0.name == "dj" }
        let scenario = query.first { $0.name == "tl" }!.value!
        precondition(request.httpMethod == "POST" && url.host == "translate.googleapis.com")
        precondition(!query.contains { $0.name == "q" })
        if scenario == "timeout" && primary {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        var code = 200
        var body = #"[[["你好","Hello"],["！","!"]],null,"en"]"#
        if primary {
            switch scenario {
            case "unavailable": code = 503
            case "limited": code = 429
            case "blocked": code = 403
            case "html": body = "<html>unavailable</html>"
            case "empty": body = #"{"sentences":[]}"#
            default: body = #"{"sentences":[{"trans":"你好"},{"trans":"！"}],"src":"en"}"#
            }
        } else {
            precondition(["timeout", "unavailable", "html", "empty"].contains(scenario))
        }
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct TranslationTests {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TranslationStub.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        for scenario in ["normal", "timeout", "unavailable", "html", "empty", "limited", "blocked"] {
            do {
                let result = try await Translator.googleRequest("Hello!", to: scenario, from: nil, session: session)
                precondition(!["limited", "blocked"].contains(scenario))
                precondition(result.text == "你好！" && result.detectedSource == "en" && result.engine == .google)
            } catch TranslationError.googleStatus(let code) {
                precondition((scenario == "limited" && code == 429) || (scenario == "blocked" && code == 403))
            }
            print("PASS", scenario)
        }
        for payload in ["null", "{}", "[]", #"{"sentences":[{"trans":"  "}]}"#, "invalid"] {
            do {
                _ = try Translator.parseGoogle(Data(payload.utf8))
                fatalError("Expected invalid response")
            } catch TranslationError.invalidResponse {}
        }
        let cancelled = Task {
            try await Translator.googleRequest("Hello!", to: "timeout", from: nil, session: session)
        }
        cancelled.cancel()
        do { _ = try await cancelled.value; fatalError("Unexpected translation") }
        catch is CancellationError {}
        catch let error as URLError where error.code == .cancelled {}
        print("PASS invalid responses and cancellation")
    }
}
