import XCTest
@testable import XiaohaBattery

private class LoginResponseStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    func responseBody(for action: String?) -> String {
        switch action {
        case "user.account.sendCodeV2":
            return #"{"code":0}"#
        case "user.account.weixinMobileLogin":
            return #"{"code":1001,"msg":"验证码错误"}"#
        case "swp.li.user.battery.list":
            return #"{"code":0,"data":[{"batteryNo":"B1"},{"batteryNo":"B2"}]}"#
        case "swp.li.user.battery.detail":
            return #"{"code":0,"data":{"batteryNo":"B1","batteryLife":89}}"#
        default:
            return #"{"code":103}"#
        }
    }

    override func startLoading() {
        let body = responseBody(for: request.url?.query)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class SuccessfulLoginStub: LoginResponseStub {
    override func responseBody(for action: String?) -> String {
        switch action {
        case "user.account.weixinMobileLogin":
            return #"{"code":0,"data":{"token":"new","ticket":"verified"}}"#
        case "swp.li.user.battery.status":
            let cells = Array(repeating: "4.200", count: 20).joined(separator: ",")
            return #"{"code":0,"data":{"batteryNo":"B1","cellVoltageList":[\#(cells)]}}"#
        default:
            return super.responseBody(for: action)
        }
    }
}

private final class UnboundAccountStub: LoginResponseStub {
    override func responseBody(for action: String?) -> String { #"{"code":0,"data":[]}"# }
}

final class PhoneLoginTests: XCTestCase {
    private func client(stub: URLProtocol.Type = LoginResponseStub.self) -> XiaohaAPIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [stub]
        return XiaohaAPIClient(urlSession: URLSession(configuration: config))
    }

    private var candidate: XiaohaSession {
        XiaohaSession(batteryNo: "B1", token: "fixture", ticket: "fixture")
    }

    func testResendCooldown() {
        let start = Date(timeIntervalSince1970: 1000)
        let deadline = start.timeIntervalSince1970 + 60
        XCTAssertEqual(PhoneLoginView.remaining(until: deadline, at: start), 60)
        XCTAssertEqual(PhoneLoginView.remaining(until: deadline, at: start.addingTimeInterval(59)), 1)
        XCTAssertEqual(PhoneLoginView.remaining(until: deadline, at: start.addingTimeInterval(60)), 0)
    }

    func testInvalidCode() async throws {
        let api = client()
        let challenge = try await api.sendLoginCode(to: "13000000000")
        do {
            _ = try await api.verifyLoginCode("0000", mobile: "13000000000",
                                              challenge: challenge, configuration: candidate)
            XCTFail("无效验证码应拒绝登录")
        } catch let error as PhoneLoginError {
            XCTAssertEqual(error.localizedDescription, "验证码错误")
        }
    }

    func testChooseBoundBattery() async throws {
        var unbound = candidate
        unbound.batteryNo = ""
        let numbers = try await client().boundBatteries(session: unbound)
        XCTAssertEqual(numbers, ["B1", "B2"])
        let empty = try await client(stub: UnboundAccountStub.self).boundBatteries(session: unbound)
        XCTAssertThrowsError(try BatteryLoginChoice(numbers: empty, previous: ""))
        XCTAssertEqual(try BatteryLoginChoice(numbers: ["B1"], previous: "").preferred, "B1")
        XCTAssertEqual(try BatteryLoginChoice(numbers: numbers, previous: "B2").preferred, "B2")
        XCTAssertNil(try BatteryLoginChoice(numbers: numbers, previous: "other").preferred)
    }

    func testSMSLoginReadsTwentyCells() async throws {
        let api = client(stub: SuccessfulLoginStub.self)
        let challenge = try await api.sendLoginCode(to: "13000000000")
        var verified = try await api.verifyLoginCode("123456", mobile: "13000000000",
                                                    challenge: challenge, configuration: candidate)
        XCTAssertEqual(verified.token, "new")
        XCTAssertEqual(verified.ticket, "verified")
        let numbers = try await api.boundBatteries(session: verified)
        let choice = try BatteryLoginChoice(numbers: numbers, previous: candidate.batteryNo)
        verified.batteryNo = try XCTUnwrap(choice.preferred)
        let sample = try await api.verifiedBatterySample(for: verified)
        XCTAssertEqual(sample.batteryNo, "B1")
        XCTAssertEqual(sample.cells.list.compactMap { $0 }.count, 20)
    }

    @MainActor func testFailedBatteryVerificationKeepsSessionAndSample() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = BatteryViewModel(storage: BatteryStorage(baseURL: directory), apiClient: client())
        var original = candidate
        original.token = "previous"
        model.session = original
        let oldSample = BatterySample(at: 100, status: [:], detail: ["batteryLife": .number(82)])
        model.latestSample = oldSample
        do {
            try await model.activatePhoneSession(candidate)
            XCTFail("状态查询失败应保留原配置")
        } catch let error as XiaohaAPIError {
            XCTAssertEqual(error, .sessionExpired)
        }
        XCTAssertEqual(model.session, original)
        XCTAssertEqual(model.latestSample, oldSample)
    }
}
