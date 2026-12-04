import Foundation

/**
 * 小哈接口请求错误类型
 */
enum XiaohaAPIError: LocalizedError, Equatable {
    case missingConfiguration
    case httpStatus(Int)
    case sessionExpired
    case rateLimited
    case apiCode(String)
    case invalidResponse
    case batteryMismatch
    case invalidBatteryData
    case network(String)

    var isFatalForPolling: Bool {
        switch self {
        case .sessionExpired, .rateLimited, .missingConfiguration:
            return true
        case .httpStatus(let code):
            return code == 401 || code == 403 || code == 429
        default:
            return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingConfiguration: return "尚未配置账号或密钥"
        case .httpStatus(let code): return "HTTP \(code)"
        case .sessionExpired: return "登录已失效"
        case .rateLimited: return "HTTP 429"
        case .apiCode(let code): return "接口错误 \(code)"
        case .invalidResponse: return "响应解析失败"
        case .batteryMismatch: return "电池编号不匹配"
        case .invalidBatteryData: return "电池数据异常"
        case .network(let message): return message
        }
    }
}

/**
 * 小哈云端接口客户端 直连官方接口并本地完成加密签名
 */
struct XiaohaAPIClient {
    static let shared = XiaohaAPIClient()

    private struct RequestPayload: Encodable {
        let systemCode: String
        let version: String
        let appVersion: String
        let action: String
        let cityCode: String
        let batteryNo: String?
        let token: String
        let ticket: String
        let chaosChangeBattery: Bool
    }

    private static let rateLimitRegex = try! NSRegularExpression(
        pattern: "限流|请求过于频繁|请求频繁|操作频繁|too many requests",
        options: [.caseInsensitive]
    )

    let urlSession: URLSession

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    func fetchDetail(session: XiaohaSession) async throws -> [String: JSONValue] {
        try await query(session: session, action: "swp.li.user.battery.detail")
    }

    func fetchStatus(session: XiaohaSession) async throws -> [String: JSONValue] {
        try await query(session: session, action: "swp.li.user.battery.status")
    }

    func query(session: XiaohaSession, action: String) async throws -> [String: JSONValue] {
        guard session.isReadyForRequest else {
            throw XiaohaAPIError.missingConfiguration
        }
        let value = try await requestData(session: session, action: action, batteryNo: session.batteryNo)
        guard let data = value.objectValue else { throw XiaohaAPIError.invalidBatteryData }
        if let number = data["batteryNo"]?.stringValue, !number.isEmpty, number != session.batteryNo {
            throw XiaohaAPIError.batteryMismatch
        }
        return data
    }

    func boundBatteries(session: XiaohaSession) async throws -> [String] {
        let value = try await requestData(session: session, action: "swp.li.user.battery.list", batteryNo: nil)
        if value == .null { return [] }
        guard let items = value.arrayValue else { throw XiaohaAPIError.invalidResponse }
        var numbers: [String] = []
        for item in items {
            guard let number = item.objectValue?["batteryNo"]?.stringValue, !number.isEmpty else {
                throw XiaohaAPIError.invalidBatteryData
            }
            if !numbers.contains(number) { numbers.append(number) }
        }
        return numbers
    }

    private func requestData(session: XiaohaSession, action: String, batteryNo: String?) async throws -> JSONValue {
        let payload = RequestPayload(
            systemCode: "LB64",
            version: session.version,
            appVersion: session.appVersion,
            action: action,
            cityCode: session.cityCode,
            batteryNo: batteryNo,
            token: session.token,
            ticket: session.ticket,
            chaosChangeBattery: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let plainData = try encoder.encode(payload)
        guard let plain = String(data: plainData, encoding: .utf8) else {
            throw XiaohaAPIError.invalidResponse
        }

        let timestamp = String(Int64(Date().timeIntervalSince1970 * 1000))
        let nonce = String(Int.random(in: 100_000...999_999))
        let signature = XiaohaCrypto.hmacSHA1Hex(plain + timestamp + nonce, key: session.effectiveSignKey)
        let encryptedBody = try XiaohaCrypto.encrypt(plain, key: session.effectiveAESKey)

        guard let url = URL(string: "\(session.effectiveHost)/api?\(action)") else {
            throw XiaohaAPIError.invalidResponse
        }
        var request = URLRequest(url: url, timeoutInterval: 9)
        request.httpMethod = "POST"
        request.httpBody = Data(encryptedBody.utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "chaos")
        request.setValue("pro-1.1.3-beta.1", forHTTPHeaderField: "x-chaos-env")
        request.setValue("LB64", forHTTPHeaderField: "systemCode")
        request.setValue(timestamp, forHTTPHeaderField: "timestamp")
        request.setValue(nonce, forHTTPHeaderField: "nonce")
        request.setValue(signature, forHTTPHeaderField: "signature")
        request.setValue("https://servicewechat.com/wx9d7f582059211357/12/page-frame.html", forHTTPHeaderField: "Referer")
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.75(0x18004b66) NetType/4G Language/zh_CN",
            forHTTPHeaderField: "User-Agent"
        )

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw XiaohaAPIError.network("网络请求失败")
        }
        guard let http = response as? HTTPURLResponse else {
            throw XiaohaAPIError.invalidResponse
        }
        guard http.statusCode == 200 else {
            throw XiaohaAPIError.httpStatus(http.statusCode)
        }
        guard let raw = String(data: data, encoding: .utf8) else {
            throw XiaohaAPIError.invalidResponse
        }

        let object: [String: JSONValue]
        do {
            object = try XiaohaCrypto.unwrapResponseObject(raw: raw, aesKey: session.effectiveAESKey)
        } catch {
            throw XiaohaAPIError.invalidResponse
        }

        guard let codeNum = object["code"]?.intValue else {
            throw XiaohaAPIError.invalidResponse
        }
        if codeNum != 0 {
            if codeNum == 103 {
                throw XiaohaAPIError.sessionExpired
            }
            let message = object["message"]?.stringValue ?? object["msg"]?.stringValue ?? ""
            let msgRange = NSRange(location: 0, length: message.utf16.count)
            if codeNum == 429 || Self.rateLimitRegex.firstMatch(in: message, options: [], range: msgRange) != nil {
                throw XiaohaAPIError.rateLimited
            }
            throw XiaohaAPIError.apiCode(String(codeNum))
        }
        guard let payloadData = object["data"] else {
            throw XiaohaAPIError.invalidBatteryData
        }
        return payloadData
    }
}
