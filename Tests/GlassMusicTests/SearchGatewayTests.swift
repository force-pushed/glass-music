import XCTest
@testable import GlassMusic

final class SearchGatewayTests: XCTestCase {
    private let enabledKey = "glass.search.relay"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: enabledKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: enabledKey)
        super.tearDown()
    }

    func testRelayIsOptInWhenUnset() {
        XCTAssertFalse(SearchGateway.isEnabled, "未设置时默认直连")
        UserDefaults.standard.set(true, forKey: enabledKey)
        XCTAssertTrue(SearchGateway.isEnabled)
        UserDefaults.standard.set(false, forKey: enabledKey)
        XCTAssertFalse(SearchGateway.isEnabled)
    }

    func testRelayPrefersHTTPSDomainAndRetainsLegacyIPEndpoint() {
        XCTAssertEqual(SearchGateway.relayURL.scheme, "https")
        XCTAssertEqual(SearchGateway.relayURL.host, "glassmusic.xin")
        XCTAssertEqual(SearchGateway.relayURL.path, "/glassmusic/api/relay")
        XCTAssertEqual(SearchGateway.fallbackRelayURL.scheme, "http")
        XCTAssertEqual(SearchGateway.fallbackRelayURL.host, "8.163.69.242")
        XCTAssertEqual(SearchGateway.fallbackRelayURL.path, SearchGateway.relayURL.path)
    }

    private func upstreamRequest() -> URLRequest {
        var request = URLRequest(url: URL(string: "https://songsearch.kugou.com/song_search_v2?keyword=fixture")!)
        request.httpMethod = "POST"
        request.httpBody = Data("{\"query\":\"fixture\"}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("anonymous=fixture", forHTTPHeaderField: "Cookie")
        return request
    }

    private func outerResponse(_ request: URLRequest, status: Int = 200, upstreamStatus: Int = 200,
                               body: Data = Data("fixture".utf8)) throws -> (Data, URLResponse) {
        let envelope = try JSONSerialization.data(withJSONObject: [
            "status": upstreamStatus,
            "body": body.base64EncodedString(),
            "contentType": "application/json"
        ])
        return (envelope, try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: status,
                                                       httpVersion: "HTTP/1.1", headerFields: nil)))
    }

    func testHTTPSRelayPreservesPayloadAndUpstreamStatusWithoutRetry() async throws {
        let upstream = upstreamRequest()
        var attempts: [URLRequest] = []
        let (body, response) = try await SearchGateway.relay(upstream) { request in
            attempts.append(request)
            // A provider's auth/status failure is not a relay outage.
            return try self.outerResponse(request, upstreamStatus: 401)
        }
        let relay = try XCTUnwrap(attempts.first)
        XCTAssertEqual(attempts.count, 1)
        XCTAssertEqual(relay.url, SearchGateway.relayURL)
        XCTAssertEqual(relay.httpMethod, "POST")
        XCTAssertFalse(relay.httpShouldHandleCookies)
        XCTAssertEqual(relay.value(forHTTPHeaderField: "X-GlassMusic-Key"), SearchGateway.apiKey)
        XCTAssertNil(relay.value(forHTTPHeaderField: "Cookie"))
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(relay.httpBody)) as? [String: Any])
        let headers = try XCTUnwrap(payload["headers"] as? [String: String])
        XCTAssertFalse(headers.keys.contains { $0.lowercased() == "cookie" })
        XCTAssertEqual(payload["method"] as? String, upstream.httpMethod)
        XCTAssertEqual(payload["url"] as? String, upstream.url?.absoluteString)
        XCTAssertEqual(payload["body"] as? String, upstream.httpBody?.base64EncodedString())
        XCTAssertEqual(body, Data("fixture".utf8))
        XCTAssertEqual(response.url, upstream.url)
        XCTAssertEqual(response.statusCode, 401)
        XCTAssertEqual(response.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }

    func testEligibleTransportFailuresRetryOldIPEndpointOnce() async throws {
        for code in [URLError.Code.cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
                     .networkConnectionLost, .timedOut] {
            var attempts: [URLRequest] = []
            _ = try await SearchGateway.relay(upstreamRequest()) { request in
                attempts.append(request)
                if attempts.count == 1 { throw URLError(code) }
                return try self.outerResponse(request)
            }
            XCTAssertEqual(attempts.compactMap(\.url), [SearchGateway.relayURL, SearchGateway.fallbackRelayURL])
            XCTAssertEqual(attempts.map(\.timeoutInterval), [5, 3])
            XCTAssertEqual(attempts[0].httpBody, attempts[1].httpBody)
        }
    }

    func testUnavailableGatewayStatusesRetryOldIPEndpointOnce() async throws {
        for status in [404, 502, 503, 504] {
            var attempts: [URL] = []
            _ = try await SearchGateway.relay(upstreamRequest()) { request in
                attempts.append(try XCTUnwrap(request.url))
                return try self.outerResponse(request, status: attempts.count == 1 ? status : 200)
            }
            XCTAssertEqual(attempts, [SearchGateway.relayURL, SearchGateway.fallbackRelayURL])
        }
    }

    func testNoHTTPFallbackForCredentialsRateLimitsRedirectsOrUnexpectedHTTPFailures() async throws {
        for status in [301, 307, 400, 401, 403, 407, 429, 500] {
            var attempts: [URL] = []
            do {
                _ = try await SearchGateway.relay(upstreamRequest()) { request in
                    attempts.append(try XCTUnwrap(request.url))
                    return try self.outerResponse(request, status: status)
                }
                XCTFail("Expected gateway HTTP failure: \(status)")
            } catch {
                XCTAssertEqual(attempts, [SearchGateway.relayURL])
            }
        }
    }

    func testNoHTTPFallbackForTLSAndCancellation() async throws {
        for code in [URLError.Code.serverCertificateUntrusted, .serverCertificateHasBadDate,
                     .secureConnectionFailed, .cancelled, .notConnectedToInternet] {
            var attempts: [URL] = []
            do {
                _ = try await SearchGateway.relay(upstreamRequest()) { request in
                    attempts.append(try XCTUnwrap(request.url))
                    throw URLError(code)
                }
                XCTFail("Expected original URL failure")
            } catch {
                XCTAssertEqual((error as? URLError)?.code, code)
                XCTAssertEqual(attempts, [SearchGateway.relayURL])
            }
        }
    }

    func testNoHTTPFallbackForCredentialBearingUpstreamRequests() async throws {
        var auth = upstreamRequest()
        auth.setValue("Bearer fixture", forHTTPHeaderField: "Authorization")
        var cookie = upstreamRequest()
        cookie.setValue("__csrf=fixture; MUSIC_U=fixture", forHTTPHeaderField: "Cookie")
        var query = upstreamRequest()
        query.url = URL(string: "https://songsearch.kugou.com/song_search_v2?token=fixture")
        var body = upstreamRequest()
        body.httpBody = Data("{\"nested\":{\"access_token\":\"fixture\"}}".utf8)
        for upstream in [auth, cookie, query, body] {
            var attempts: [URL] = []
            do {
                _ = try await SearchGateway.relay(upstream) { request in
                    attempts.append(try XCTUnwrap(request.url))
                    throw URLError(.cannotFindHost)
                }
                XCTFail("Credential-bearing request must not downgrade")
            } catch {
                XCTAssertEqual(attempts, [SearchGateway.relayURL])
            }
        }
    }

    func testMalformedHTTPSResponseDoesNotDowngrade() async throws {
        var attempts: [URL] = []
        do {
            _ = try await SearchGateway.relay(upstreamRequest()) { request in
                attempts.append(try XCTUnwrap(request.url))
                return (Data("not-json".utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
                                                              httpVersion: nil, headerFields: nil)!)
            }
            XCTFail("Expected malformed relay response failure")
        } catch {
            XCTAssertEqual(attempts, [SearchGateway.relayURL])
        }
    }

    func testFailedLegacyRequestIsNotRetriedAgain() async throws {
        var attempts: [URL] = []
        do {
            _ = try await SearchGateway.relay(upstreamRequest()) { request in
                attempts.append(try XCTUnwrap(request.url))
                throw URLError(.timedOut)
            }
            XCTFail("Expected fallback transport failure")
        } catch {
            XCTAssertEqual(attempts, [SearchGateway.relayURL, SearchGateway.fallbackRelayURL])
        }
    }
}
