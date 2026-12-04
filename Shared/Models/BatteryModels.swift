import Foundation

/**
 * 存储在钥匙串中的个人账号与协议会话配置
 */
struct XiaohaSession: Codable, Equatable, Sendable {
    var batteryNo: String
    var token: String
    var ticket: String
    var cityCode: String
    var version: String
    var appVersion: String
    var host: String
    var aesKey: String
    var signKey: String

    init(
        batteryNo: String,
        token: String,
        ticket: String,
        cityCode: String = BuildDefaults.defaultCityCode,
        version: String = BuildDefaults.defaultVersion,
        appVersion: String = BuildDefaults.defaultAppVersion,
        host: String = BuildDefaults.defaultHost,
        aesKey: String = "",
        signKey: String = ""
    ) {
        self.batteryNo = batteryNo.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.ticket = ticket.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCity = cityCode.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cityCode = cleanCity.isEmpty ? BuildDefaults.defaultCityCode : cleanCity
        let cleanVersion = version.trimmingCharacters(in: .whitespacesAndNewlines)
        self.version = cleanVersion.isEmpty ? BuildDefaults.defaultVersion : cleanVersion
        let cleanAppVersion = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        self.appVersion = cleanAppVersion.isEmpty ? BuildDefaults.defaultAppVersion : cleanAppVersion
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.host = cleanHost.isEmpty ? BuildDefaults.defaultHost : cleanHost
        self.aesKey = aesKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.signKey = signKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveHost: String {
        host.isEmpty ? BuildDefaults.defaultHost : host
    }

    var effectiveAESKey: String {
        aesKey.isEmpty ? BuildDefaults.aesKey : aesKey
    }

    var effectiveSignKey: String {
        signKey.isEmpty ? BuildDefaults.signKey : signKey
    }

    var hasProtocolKeys: Bool {
        !effectiveAESKey.isEmpty && !effectiveSignKey.isEmpty
    }

    var isReadyForRequest: Bool {
        !batteryNo.isEmpty && !token.isEmpty && !ticket.isEmpty && hasProtocolKeys
    }

    /**
     * 导出包含生效主机与协议密钥的 JSON 文本 便于跨设备一键复制与导入
     */
    func encodedExportString() throws -> String {
        let payload = XiaohaSession(
            batteryNo: batteryNo,
            token: token,
            ticket: ticket,
            cityCode: cityCode,
            version: version,
            appVersion: appVersion,
            host: effectiveHost,
            aesKey: effectiveAESKey,
            signKey: effectiveSignKey
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(payload)
        return String(decoding: data, as: UTF8.self)
    }
}

/**
 * 单体电芯的高亮分类
 */
enum CellHighlight: Equatable, Sendable {
    case highest
    case lowest
    case normal
}

/**
 * 单体电压解析结果 包含 20 串原位读数 极值 压差及并列高亮串号
 */
struct CellReadings: Codable, Equatable, Sendable {
    let list: [Double?]
    let high: Double?
    let low: Double?
    let deltaMV: Int?
    let highIndices: [Int]
    let lowIndices: [Int]

    var isAllEqual: Bool {
        deltaMV == 0
    }

    var slotCount: Int {
        max(20, list.count)
    }

    func voltage(at oneBasedIndex: Int) -> Double? {
        let idx = oneBasedIndex - 1
        guard idx >= 0, idx < list.count else { return nil }
        return list[idx]
    }

    func highlight(at oneBasedIndex: Int) -> CellHighlight {
        guard let delta = deltaMV, delta > 0 else { return .normal }
        if highIndices.contains(oneBasedIndex) { return .highest }
        if lowIndices.contains(oneBasedIndex) { return .lowest }
        return .normal
    }

    private static let cellVoltRegex = try! NSRegularExpression(
        pattern: #"^(\d+(?:\.\d+)?)(?:\s*/?\s*V)?$"#,
        options: [.caseInsensitive]
    )

    /**
     * 解析单体电压字段 支持纯数字或带 V 单位的字符串
     */
    static func parseCellVolts(_ value: JSONValue?) -> Double? {
        guard let value else { return nil }
        let parsed: Double?
        switch value {
        case .number(let number):
            parsed = number.isFinite ? number : nil
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let range = NSRange(location: 0, length: trimmed.utf16.count)
            guard let match = cellVoltRegex.firstMatch(in: trimmed, options: [], range: range),
                  let numRange = Range(match.range(at: 1), in: trimmed) else {
                return nil
            }
            parsed = Double(trimmed[numRange])
        default:
            parsed = nil
        }
        guard let voltage = parsed, voltage.isFinite, voltage >= 0, voltage <= 6 else { return nil }
        return voltage
    }

    /**
     * 从状态字典提取全部单体电压 计算毫伏级压差与最高最低串号
     */
    static func from(status: [String: JSONValue]) -> CellReadings {
        let rawList = (status["cellVoltageList"]?.arrayValue ?? []).map(parseCellVolts)
        let validList = rawList.compactMap { $0 }
        let fieldMax = parseCellVolts(status["cellMaxVoltage"])
        let fieldMin = parseCellVolts(status["cellMinVoltage"])

        let high: Double?
        let low: Double?
        if rawList.count == 20, validList.count == 20,
           let listMax = validList.max(), let listMin = validList.min() {
            if let fieldMax, let fieldMin,
               abs(fieldMax - listMax) < 0.0005, abs(fieldMin - listMin) < 0.0005 {
                high = fieldMax
                low = fieldMin
            } else {
                high = listMax
                low = listMin
            }
        } else if let listMax = validList.max(), let listMin = validList.min() {
            if let fieldMax, let fieldMin, fieldMax >= fieldMin,
               fieldMax + 0.0005 >= listMax, fieldMin - 0.0005 <= listMin {
                high = fieldMax
                low = fieldMin
            } else {
                high = listMax
                low = listMin
            }
        } else if let fieldMax, let fieldMin, fieldMax >= fieldMin {
            high = fieldMax
            low = fieldMin
        } else {
            high = nil
            low = nil
        }

        let deltaMV: Int?
        if let high, let low, high >= low {
            deltaMV = Int((high * 1000.0).rounded()) - Int((low * 1000.0).rounded())
        } else {
            deltaMV = nil
        }

        if deltaMV == 0 {
            return CellReadings(list: rawList, high: high, low: low, deltaMV: 0, highIndices: [], lowIndices: [])
        }

        func matchingIndices(target: Double?, fallbackKey: String) -> [Int] {
            guard let target else { return [] }
            var matches: [Int] = []
            for (idx, item) in rawList.enumerated() {
                if let item, abs(item - target) < 0.0005 {
                    matches.append(idx + 1)
                }
            }
            if !matches.isEmpty {
                return matches
            }
            if let given = status[fallbackKey]?.intValue, given >= 1, given <= max(20, rawList.count) {
                return [given]
            }
            return []
        }

        let highIndices = matchingIndices(target: high, fallbackKey: "maxCellVoltageNo")
        let lowIndices = matchingIndices(target: low, fallbackKey: "minCellVoltageNo")
        return CellReadings(
            list: rawList,
            high: high,
            low: low,
            deltaMV: deltaMV,
            highIndices: highIndices,
            lowIndices: lowIndices
        )
    }
}

/**
 * 电池温度探头读数
 */
struct ProbeTemperature: Identifiable, Equatable, Sendable {
    let id: Int
    let value: Double?
}

/**
 * 单次电池采样完整快照 与 Scriptable 采集文件结构保持兼容
 */
struct BatterySample: Codable, Equatable, Identifiable, Sendable {
    let at: Int64
    let status: [String: JSONValue]
    let detail: [String: JSONValue]

    var id: Int64 { at }

    var fetchedDate: Date {
        Date(timeIntervalSince1970: Double(at) / 1000.0)
    }

    var cells: CellReadings {
        CellReadings.from(status: status)
    }

    var soc: Double? {
        guard let value = detail["batteryLife"]?.doubleValue, value >= 0, value <= 100 else { return nil }
        return value
    }

    var chargeStatus: String {
        detail["chargeStatus"]?.stringValue ?? ""
    }

    var isCharging: Bool {
        chargeStatus == "1"
    }

    var chargeStatusText: String {
        switch chargeStatus {
        case "0": return "未充电"
        case "1": return "充电中"
        default: return chargeStatus
        }
    }

    var totalVoltage: Double? {
        pickNumber(in: status, keys: ["voltage", "totalVoltage"])
    }

    var current: Double? {
        pickNumber(in: status, keys: ["current"]) ?? pickNumber(in: detail, keys: ["current"])
    }

    var soh: Double? {
        guard let value = pickNumber(in: detail, keys: ["soh", "batteryHealth"]),
              value >= 0, value <= 100 else { return nil }
        return value
    }

    var cycles: Double? {
        guard let value = pickNumber(in: detail, keys: ["chargeCount", "cycleTimes", "cycleCount", "totalCycleTimes"]),
              value >= 0 else { return nil }
        return value
    }

    var envTemp: Double? {
        status["envTemperature"]?.doubleValue
    }

    var mosTemp: Double? {
        status["mosTemperature"]?.doubleValue
    }

    var probeTemps: [ProbeTemperature] {
        let suffixes = ["One", "Two", "Three", "Four"]
        return suffixes.enumerated().map { idx, suffix in
            ProbeTemperature(id: idx + 1, value: status["batteryTemperature\(suffix)"]?.doubleValue)
        }
    }

    var batteryNo: String? {
        status["batteryNo"]?.stringValue ?? detail["batteryNo"]?.stringValue
    }

    var reportedDate: Date? {
        BatteryDateFormatter.parseTimestamp(
            status["reportTime"] ?? detail["batteryLifeTimestamp"] ?? detail["reportTime"]
        )
    }

    var widgetReportedDate: Date? {
        BatteryDateFormatter.parseTimestamp(
            detail["batteryLifeTimestamp"] ?? detail["reportTime"] ?? status["reportTime"]
        )
    }

    /**
     * 计算用于采集去重的业务读数签名 忽略所有时间戳字段
     */
    func businessSignature() -> String {
        let pair = JSONValue.array([.object(status), .object(detail)])
        return pair.strippingTimestamps().canonicalString()
    }

    /**
     * 校验状态字典是否包含除电池编号外的有效业务读数
     */
    static func hasMeaningfulBusinessData(in status: [String: JSONValue]) -> Bool {
        guard case .object(let stripped) = JSONValue.object(status).strippingTimestamps() else {
            return false
        }
        return stripped.contains { key, value in
            key != "batteryNo" && value != .null
        }
    }

    private func pickNumber(in dict: [String: JSONValue], keys: [String]) -> Double? {
        for key in keys {
            if let value = dict[key]?.doubleValue {
                return value
            }
        }
        return nil
    }
}

/**
 * 主 App 与桌面小组件共享的轻量显示快照
 */
struct WidgetSnapshot: Codable, Equatable, Sendable {
    let batteryNo: String
    let soc: Double?
    let chargeStatus: String
    let voltage: Double?
    let current: Double?
    let maxCellVoltage: Double?
    let minCellVoltage: Double?
    let cellReadings: CellReadings?
    let reportedAt: Date?
    let fetchedAt: Date
    let lastFetchFailed: Bool

    init(
        batteryNo: String,
        soc: Double?,
        chargeStatus: String,
        voltage: Double?,
        current: Double?,
        maxCellVoltage: Double?,
        minCellVoltage: Double?,
        cellReadings: CellReadings? = nil,
        reportedAt: Date?,
        fetchedAt: Date,
        lastFetchFailed: Bool
    ) {
        self.batteryNo = batteryNo
        self.soc = soc
        self.chargeStatus = chargeStatus
        self.voltage = voltage
        self.current = current
        self.maxCellVoltage = maxCellVoltage
        self.minCellVoltage = minCellVoltage
        self.cellReadings = cellReadings
        self.reportedAt = reportedAt
        self.fetchedAt = fetchedAt
        self.lastFetchFailed = lastFetchFailed
    }

    var isCharging: Bool {
        chargeStatus == "1"
    }

    /**
     * 返回用于大号小组件展示的单体读数 缺失明细时回退至最高与最低极值
     */
    var resolvedCellReadings: CellReadings {
        if let cellReadings {
            return cellReadings
        }
        let deltaMV: Int?
        if let maxCellVoltage, let minCellVoltage, maxCellVoltage >= minCellVoltage {
            deltaMV = Int((maxCellVoltage * 1000.0).rounded()) - Int((minCellVoltage * 1000.0).rounded())
        } else {
            deltaMV = nil
        }
        return CellReadings(
            list: [],
            high: maxCellVoltage,
            low: minCellVoltage,
            deltaMV: deltaMV,
            highIndices: [],
            lowIndices: []
        )
    }

    static func from(sample: BatterySample, batteryNo: String, lastFetchFailed: Bool) -> WidgetSnapshot {
        let readings = sample.cells
        return WidgetSnapshot(
            batteryNo: sample.batteryNo ?? batteryNo,
            soc: sample.soc,
            chargeStatus: sample.chargeStatus,
            voltage: sample.totalVoltage,
            current: sample.current,
            maxCellVoltage: readings.high,
            minCellVoltage: readings.low,
            cellReadings: readings,
            reportedAt: sample.widgetReportedDate,
            fetchedAt: sample.fetchedDate,
            lastFetchFailed: lastFetchFailed
        )
    }

    func markingFailed(_ failed: Bool) -> WidgetSnapshot {
        WidgetSnapshot(
            batteryNo: batteryNo,
            soc: soc,
            chargeStatus: chargeStatus,
            voltage: voltage,
            current: current,
            maxCellVoltage: maxCellVoltage,
            minCellVoltage: minCellVoltage,
            cellReadings: cellReadings,
            reportedAt: reportedAt,
            fetchedAt: fetchedAt,
            lastFetchFailed: failed
        )
    }

    func withCellReadings(_ readings: CellReadings?) -> WidgetSnapshot {
        WidgetSnapshot(
            batteryNo: batteryNo,
            soc: soc,
            chargeStatus: chargeStatus,
            voltage: voltage,
            current: current,
            maxCellVoltage: maxCellVoltage ?? readings?.high,
            minCellVoltage: minCellVoltage ?? readings?.low,
            cellReadings: readings,
            reportedAt: reportedAt,
            fetchedAt: fetchedAt,
            lastFetchFailed: lastFetchFailed
        )
    }
}

/**
 * 单次骑行采集的目录摘要
 */
struct RideSessionSummary: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let startedAt: Date?
    let sampleCount: Int
}

/**
 * 电池相关时间戳解析与格式化工具
 */
enum BatteryDateFormatter {
    private static let widgetFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    private static let secondFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm:ss"
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let parseFormats = [
        "yyyy-MM-dd HH:mm:ss",
        "yyyy/MM/dd HH:mm:ss",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
        "yyyy-MM-dd'T'HH:mm:ssZ"
    ]

    static func parseTimestamp(_ value: JSONValue?) -> Date? {
        guard let value else { return nil }
        if let numeric = value.doubleValue {
            let seconds = numeric < 1_000_000_000_000 ? numeric : numeric / 1000.0
            return Date(timeIntervalSince1970: seconds)
        }
        guard let text = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) {
            return date
        }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        for format in parseFormats {
            parser.dateFormat = format
            if let date = parser.date(from: text) {
                return date
            }
        }
        return nil
    }

    static func dateFromEpochID(_ id: String) -> Date? {
        guard let numeric = Double(id), numeric.isFinite else { return nil }
        let seconds = numeric < 1_000_000_000_000 ? numeric : numeric / 1000.0
        return Date(timeIntervalSince1970: seconds)
    }

    static func widgetTime(_ date: Date?) -> String {
        guard let date else { return "—" }
        return widgetFormatter.string(from: date)
    }

    static func detailTime(_ date: Date?) -> String {
        guard let date else { return "" }
        return secondFormatter.string(from: date)
    }

    static func fullTime(_ date: Date?) -> String {
        guard let date else { return "" }
        return fullFormatter.string(from: date)
    }
}
