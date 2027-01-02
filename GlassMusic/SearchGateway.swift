import Foundation

/// 搜索中转（可选）：开启后搜索请求先交给自建服务器转发到各平台，再按平台原样响应交给原有解析。
/// - 默认关闭（opt-in）：「设置」里没有开关，如确需启用把 glass.search.relay 置为 true；
/// - 优先 HTTPS 域名；仅明确的连通性/网关故障可尝试一次旧 IP HTTP，TLS/证书、鉴权及限流错误不降级；
/// - 加密 / 签名仍在 App 端完成（NetEaseCrypto / QQ payload / 酷狗参数），服务器不保存任何密钥；
/// - 发送前剥离 Cookie，服务器接触不到登录态；
/// - 服务器只放行三个平台的接口域名，并按「方法 + 地址 + 请求体」做 10 分钟缓存；
/// - 中转失败 / 超时自动直连，搜索不受影响。
enum SearchGateway {
    static let relayURL = URL(string: "https://glassmusic.xin/glassmusic/api/relay")!
    static let fallbackRelayURL = URL(string: "http://8.163.69.242/glassmusic/api/relay")!
    static let apiKey = "4020acff468d99e8eaf8dfabdf8d1474"
    private static let enabledKey = "glass.search.relay"

    /// 默认关闭（未设置时全部直连）；只有明确写入 true 才走中转
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? false
    }

    // Relay requests must not inherit platform session cookies or follow a redirect
    // (which could forward the gateway header to a different host or disable TLS).
    private final class RelayRedirectBlocker: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let relaySession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 8
        return URLSession(configuration: configuration, delegate: RelayRedirectBlocker(), delegateQueue: nil)
    }()

    private enum RelayError: LocalizedError {
        case httpStatus(Int)
        case invalidEnvelope

        var errorDescription: String? {
            switch self {
            case .httpStatus(let status): return "搜索中转失败（\(status)）"
            case .invalidEnvelope: return "搜索中转响应格式无效"
            }
        }
    }

    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)

    /// 经服务器转发一个已经构造好的请求；返回与直连等价的 (body, HTTPURLResponse)。
    /// 只有网络 / 网关层面的错误才会抛出（调用方据此直连重试）；平台返回的非 200 原样返回。
    static func relay(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await relay(request, transport: { try await relaySession.data(for: $0) })
    }

    /// The injectable transport keeps fallback tests fully offline.
    static func relay(_ request: URLRequest, transport: Transport) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        var headers: [String: String] = [:]
        for (name, value) in request.allHTTPHeaderFields ?? [:] where name.lowercased() != "cookie" {
            headers[name] = value
        }
        let payload: [String: Any] = [
            "method": request.httpMethod ?? "GET",
            "url": url.absoluteString,
            "headers": headers,
            "body": request.httpBody?.base64EncodedString() ?? "",
        ]
        let payloadData = try JSONSerialization.data(withJSONObject: payload)
        let permitsLegacyFallback = !hasCredentialBearingRequest(request, url: url, headers: headers)

        do {
            return try await send(payloadData, destination: relayURL, upstream: url,
                                  timeout: 5, transport: transport)
        } catch {
            try Task.checkCancellation()
            guard permitsLegacyFallback, isLegacyFallbackEligible(error) else { throw error }
            return try await send(payloadData, destination: fallbackRelayURL, upstream: url,
                                  timeout: 3, transport: transport)
        }
    }

    /// Use the historical fixed-IP endpoint only when the HTTPS service is unreachable,
    /// or its route / reverse proxy is unavailable. Never downgrade on TLS trust errors,
    /// rejected credentials, rate limits, unexpected redirects or malformed responses.
    private static func isLegacyFallbackEligible(_ error: Error) -> Bool {
        if let relayError = error as? RelayError, case .httpStatus(let status) = relayError {
            return [404, 502, 503, 504].contains(status)
        }
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .networkConnectionLost, .timedOut:
            return true
        default:
            return false
        }
    }

    private static func hasCredentialBearingRequest(_ request: URLRequest, url: URL, headers: [String: String]) -> Bool {
        func looksSensitive(_ name: String) -> Bool {
            let key = name.lowercased()
            return key.contains("authorization") || key.contains("credential")
                || key.contains("token") || key.contains("secret") || key.contains("password")
                || ["auth", "apikey", "api_key", "x-api-key", "__csrf", "music_u", "music_a",
                    "qm_keyst", "qqmusic_key", "p_skey", "skey", "session", "sessionid"].contains(key)
        }
        if url.user != nil || url.password != nil || headers.keys.contains(where: looksSensitive) {
            return true
        }
        if URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .contains(where: { looksSensitive($0.name) }) == true { return true }

        // NetEase WEAPI may embed CSRF inside the encrypted search payload; even
        // after dropping Cookie from the relay envelope, a signed-in request must
        // not be retried over HTTP. Anonymous provider/device cookies remain OK.
        if let cookie = request.value(forHTTPHeaderField: "Cookie") {
            for pair in cookie.split(separator: ";") {
                let fields = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard fields.count == 2 else { continue }
                let name = fields[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let value = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty, looksSensitive(name) || (name == "uin" && value != "0") {
                    return true
                }
            }
        }

        // Check visible JSON/form fields too. The old search relay used
        // anonymous GET/JSON/form requests, not arbitrary binary uploads.
        guard let body = request.httpBody, !body.isEmpty else { return request.httpBodyStream != nil }
        if let json = try? JSONSerialization.jsonObject(with: body) {
            func containsSensitiveField(_ value: Any) -> Bool {
                if let dictionary = value as? [String: Any] {
                    return dictionary.contains { looksSensitive($0.key) || containsSensitiveField($0.value) }
                }
                if let array = value as? [Any] {
                    return array.contains(where: containsSensitiveField)
                }
                return false
            }
            return containsSensitiveField(json)
        }
        guard let form = String(data: body, encoding: .utf8),
              let items = URLComponents(string: "?" + form)?.queryItems else { return true }
        return items.contains { looksSensitive($0.name) }
    }

    private static func send(_ payloadData: Data, destination: URL, upstream: URL,
                             timeout: TimeInterval, transport: Transport) async throws -> (Data, HTTPURLResponse) {
        var relayRequest = URLRequest(url: destination, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        relayRequest.httpMethod = "POST"
        relayRequest.httpShouldHandleCookies = false
        relayRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        relayRequest.setValue(apiKey, forHTTPHeaderField: "X-GlassMusic-Key")
        relayRequest.httpBody = payloadData

        let (data, response) = try await transport(relayRequest)
        guard let http = response as? HTTPURLResponse else { throw RelayError.invalidEnvelope }
        guard http.statusCode == 200 else { throw RelayError.httpStatus(http.statusCode) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let encoded = json["body"] as? String,
              let body = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
              let status = json["status"] as? Int,
              (100...599).contains(status) else {
            throw RelayError.invalidEnvelope
        }
        var headerFields: [String: String] = [:]
        if let contentType = json["contentType"] as? String, !contentType.isEmpty {
            headerFields["Content-Type"] = contentType
        }
        let synthetic = HTTPURLResponse(url: upstream, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headerFields)
            ?? HTTPURLResponse(url: upstream, statusCode: 502, httpVersion: nil, headerFields: nil)!
        return (body, synthetic)
    }

    /// 统一入口：开启中转时先走服务器，失败再直连
    static func perform(_ request: URLRequest, session: URLSession, relay: Bool) async throws -> (Data, URLResponse) {
        if relay, isEnabled {
            do {
                return try await SearchGateway.relay(request)
            } catch {
                try Task.checkCancellation()
                if (error as? URLError)?.code == .cancelled { throw error }
                // The platform request goes directly to its provider, never to another relay.
            }
        }
        return try await session.data(for: request)
    }
}
