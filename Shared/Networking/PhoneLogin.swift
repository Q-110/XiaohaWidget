import Foundation

struct PhoneLoginError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct BatteryLoginChoice {
    let numbers: [String]
    let preferred: String?

    init(numbers: [String], previous: String) throws {
        guard !numbers.isEmpty else { throw PhoneLoginError(message: "此账号没有绑定电池") }
        self.numbers = numbers
        if numbers.contains(previous) {
            preferred = previous
        } else {
            preferred = numbers.count == 1 ? numbers[0] : nil
        }
    }
}

extension XiaohaAPIClient {
    func sendLoginCode(to mobile: String) async throws -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let identifier = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(15)
        let challenge = "\(identifier)_\(formatter.string(from: Date()))"
        _ = try await accountRequest("user.account.sendCodeV2", fields: [
            "mobile": .string(mobile), "ssid": .string(challenge)
        ])
        return challenge
    }

    func verifyLoginCode(_ code: String, mobile: String, challenge: String,
                         configuration: XiaohaSession) async throws -> XiaohaSession {
        let data = try await accountRequest("user.account.weixinMobileLogin", fields: [
            "mobile": .string(mobile), "code": .string(code), "ssid": .string(challenge),
            "platform": .number(1), "channel": .number(57)
        ])
        guard case let .string(token)? = data["token"], !token.isEmpty,
              case let .string(ticket)? = data["ticket"], !ticket.isEmpty else {
            throw PhoneLoginError(message: "登录响应缺少账号凭证")
        }
        var candidate = configuration
        candidate.token = token
        candidate.ticket = ticket
        candidate.host = BuildDefaults.defaultHost
        return candidate
    }

    private func accountRequest(_ action: String, fields: [String: JSONValue]) async throws -> [String: JSONValue] {
        var payload = fields
        payload["action"] = .string(action)
        payload["systemCode"] = .string("LB64")
        payload["env"] = .string("pro")
        let url = URL(string: "https://api.hellobike.com/api?\(action)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (body, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw XiaohaAPIError.invalidResponse }
        if http.statusCode == 429 { throw XiaohaAPIError.rateLimited }
        guard http.statusCode == 200 else { throw XiaohaAPIError.httpStatus(http.statusCode) }
        guard let object = try? JSONDecoder().decode([String: JSONValue].self, from: body),
              let code = object["code"]?.intValue else { throw XiaohaAPIError.invalidResponse }
        guard code == 0 else {
            let reason = object["msg"]?.stringValue ?? object["message"]?.stringValue
            if let reason, !reason.isEmpty { throw PhoneLoginError(message: reason) }
            throw XiaohaAPIError.apiCode(String(code))
        }
        return object["data"]?.objectValue ?? [:]
    }

    func verifiedBatterySample(for candidate: XiaohaSession) async throws -> BatterySample {
        async let detail = fetchDetail(session: candidate)
        async let status = fetchStatus(session: candidate)
        let (detailData, statusData) = try await (detail, status)
        let sample = BatterySample(at: Int64(Date().timeIntervalSince1970 * 1000),
                                   status: statusData, detail: detailData)
        guard sample.soc != nil, BatterySample.hasMeaningfulBusinessData(in: statusData),
              sample.cells.list.contains(where: { $0 != nil }) else {
            throw PhoneLoginError(message: "电池未返回有效电量或单体电压，请重试")
        }
        return sample
    }
}
