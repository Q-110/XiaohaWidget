import Foundation

/**
 * 通用无损 JSON 值 用于保留小哈接口完整字段并计算业务去重签名
 */
enum JSONValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let intVal = try? container.decode(Int64.self) {
            self = .number(Double(intVal))
        } else if let doubleVal = try? container.decode(Double.self) {
            self = .number(doubleVal)
        } else if let stringVal = try? container.decode(String.self) {
            self = .string(stringVal)
        } else if let arrayVal = try? container.decode([JSONValue].self) {
            self = .array(arrayVal)
        } else if let objectVal = try? container.decode([String: JSONValue].self) {
            self = .object(objectVal)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "无法解析 JSON 值")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .number(let value):
            if value.isFinite, value.rounded() == value,
               value >= Double(Int64.min / 2), value <= Double(Int64.max / 2) {
                try container.encode(Int64(value))
            } else {
                try container.encode(value)
            }
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    static func from(any value: Any) -> JSONValue {
        if value is NSNull {
            return .null
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.doubleValue)
        }
        if let string = value as? String {
            return .string(string)
        }
        if let array = value as? [Any] {
            return .array(array.map(JSONValue.from(any:)))
        }
        if let dict = value as? [String: Any] {
            var mapped: [String: JSONValue] = [:]
            for (key, item) in dict {
                mapped[key] = JSONValue.from(any: item)
            }
            return .object(mapped)
        }
        return .null
    }

    var stringValue: String? {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            if value.isFinite, value.rounded() == value,
               value >= Double(Int64.min / 2), value <= Double(Int64.max / 2) {
                return String(Int64(value))
            }
            return String(value)
        default:
            return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let value):
            return value.isFinite ? value : nil
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let parsed = Double(trimmed), parsed.isFinite else { return nil }
            return parsed
        default:
            return nil
        }
    }

    var intValue: Int? {
        guard let value = doubleValue, value.rounded() == value else { return nil }
        return Int(value)
    }

    var arrayValue: [JSONValue]? {
        if case .array(let array) = self { return array }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    var displayText: String {
        switch self {
        case .null:
            return ""
        case .bool(let value):
            return value ? "true" : "false"
        case .number(let value):
            if value.isFinite, value.rounded() == value,
               value >= Double(Int64.min / 2), value <= Double(Int64.max / 2) {
                return String(Int64(value))
            }
            return String(value)
        case .string(let value):
            return value
        case .array, .object:
            return canonicalString()
        }
    }

    private static let ignoredTimestampKeyRegex: NSRegularExpression = {
        let pattern = "(timestamp|report(ed)?(At|Time)|update(d)?(At|Time)|fetch(ed)?(At|Time)|sample(Time|At)|collect(Time|At)|serverTime|queryTime|^time$)"
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    private static func isTimestampKey(_ key: String) -> Bool {
        let range = NSRange(location: 0, length: key.utf16.count)
        return ignoredTimestampKeyRegex.firstMatch(in: key, options: [], range: range) != nil
    }

    /**
     * 剔除时间戳字段 保留用于变化判定的业务读数
     */
    func strippingTimestamps() -> JSONValue {
        switch self {
        case .array(let items):
            return .array(items.map { $0.strippingTimestamps() })
        case .object(let dict):
            var filtered: [String: JSONValue] = [:]
            for (key, value) in dict where !Self.isTimestampKey(key) {
                filtered[key] = value.strippingTimestamps()
            }
            return .object(filtered)
        default:
            return self
        }
    }

    /**
     * 按键名排序生成稳定 JSON 字符串 用于骑行采样的业务变化去重
     */
    func canonicalString() -> String {
        switch self {
        case .null:
            return "null"
        case .bool(let value):
            return value ? "true" : "false"
        case .number(let value):
            if value.isFinite, value.rounded() == value,
               value >= Double(Int64.min / 2), value <= Double(Int64.max / 2) {
                return String(Int64(value))
            }
            return String(value)
        case .string(let value):
            if let data = try? JSONEncoder().encode(value),
               let encoded = String(data: data, encoding: .utf8) {
                return encoded
            }
            return "\"\(value)\""
        case .array(let items):
            return "[" + items.map { $0.canonicalString() }.joined(separator: ",") + "]"
        case .object(let dict):
            let pairs = dict.keys.sorted().map { key -> String in
                let encodedKey = JSONValue.string(key).canonicalString()
                let encodedVal = (dict[key] ?? .null).canonicalString()
                return "\(encodedKey):\(encodedVal)"
            }
            return "{" + pairs.joined(separator: ",") + "}"
        }
    }
}
