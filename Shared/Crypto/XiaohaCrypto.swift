import CommonCrypto
import CryptoKit
import Foundation

/**
 * 加解密与协议解析异常
 */
enum XiaohaCryptoError: LocalizedError, Equatable {
    case invalidKeyLength
    case invalidBase64
    case invalidCipherLength
    case cryptoFailed
    case invalidUTF8
    case invalidResponseFormat
    case selfTestFailed

    var errorDescription: String? {
        switch self {
        case .invalidKeyLength: return "AES 密钥长度必须为 16 字节"
        case .invalidBase64: return "Base64 格式无效"
        case .invalidCipherLength: return "密文长度无效"
        case .cryptoFailed: return "加解密失败"
        case .invalidUTF8: return "响应编码无效"
        case .invalidResponseFormat: return "响应格式异常"
        case .selfTestFailed: return "加密自检失败"
        }
    }
}

/**
 * 从既有 Scriptable 脚本中提取的配置项
 */
struct ScriptableExtractedConfig: Equatable {
    var batteryNo: String?
    var cityCode: String?
    var host: String?
    var aesKey: String?
    var signKey: String?
}

/**
 * 小哈接口本地加解密 实现 AES-128-CBC 与 HMAC-SHA1
 */
enum XiaohaCrypto {
    /**
     * 使用 AES-128-CBC 加密明文 IV 与 Key 相同 并输出 Base64
     */
    static func encrypt(_ plainText: String, key: String) throws -> String {
        let keyData = Data(key.utf8)
        guard keyData.count == kCCKeySizeAES128 else { throw XiaohaCryptoError.invalidKeyLength }
        let inputData = Data(plainText.utf8)
        let encrypted = try cryptAES128CBC(data: inputData, keyData: keyData, operation: CCOperation(kCCEncrypt))
        return encrypted.base64EncodedString()
    }

    /**
     * 解密 Base64 密文为 UTF-8 明文
     */
    static func decrypt(_ base64Text: String, key: String) throws -> String {
        let keyData = Data(key.utf8)
        guard keyData.count == kCCKeySizeAES128 else { throw XiaohaCryptoError.invalidKeyLength }
        let compact = base64Text.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !compact.isEmpty, let cipherData = Data(base64Encoded: compact) else {
            throw XiaohaCryptoError.invalidBase64
        }
        guard !cipherData.isEmpty, cipherData.count % kCCBlockSizeAES128 == 0 else {
            throw XiaohaCryptoError.invalidCipherLength
        }
        let decrypted = try cryptAES128CBC(data: cipherData, keyData: keyData, operation: CCOperation(kCCDecrypt))
        guard let text = String(data: decrypted, encoding: .utf8) else {
            throw XiaohaCryptoError.invalidUTF8
        }
        return text
    }

    /**
     * 计算 HMAC-SHA1 并返回小写十六进制摘要
     */
    static func hmacSHA1Hex(_ message: String, key: String) -> String {
        let symmetricKey = SymmetricKey(data: Data(key.utf8))
        let code = HMAC<Insecure.SHA1>.authenticationCode(for: Data(message.utf8), using: symmetricKey)
        return code.map { String(format: "%02x", $0) }.joined()
    }

    /**
     * 校验 AES-128 与 HMAC-SHA1 标准测试向量
     */
    static func selfTest() throws {
        let nistKey = Data(0..<16)
        let nistPlain = Data([0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff])
        var out = Data(count: kCCBlockSizeAES128)
        var outLen = 0
        let status = out.withUnsafeMutableBytes { outBytes in
            nistPlain.withUnsafeBytes { plainBytes in
                nistKey.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyBytes.baseAddress,
                        kCCKeySizeAES128,
                        nil,
                        plainBytes.baseAddress,
                        nistPlain.count,
                        outBytes.baseAddress,
                        kCCBlockSizeAES128,
                        &outLen
                    )
                }
            }
        }
        let hex = out.prefix(outLen).map { String(format: "%02x", $0) }.joined()
        guard status == kCCSuccess, hex == "69c4e0d86a7b0430d8cdb78070b4c55a" else {
            throw XiaohaCryptoError.selfTestFailed
        }
        let mac = hmacSHA1Hex("The quick brown fox jumps over the lazy dog", key: "key")
        guard mac == "de7c9b85b8b78aa6bc8a7a36f70a90701c9db4d9" else {
            throw XiaohaCryptoError.selfTestFailed
        }
        let sampleKey = "0123456789abcdef"
        let cipher = try encrypt("测试 53%", key: sampleKey)
        let restored = try decrypt(cipher, key: sampleKey)
        guard restored == "测试 53%" else {
            throw XiaohaCryptoError.selfTestFailed
        }
    }

    /**
     * 逐层剥离 JSON 字符串包装或密文 返回顶层 JSON 对象
     */
    static func unwrapResponseObject(raw: String, aesKey: String) throws -> [String: JSONValue] {
        var current = stripBOMAndTrim(raw)
        for _ in 0..<4 {
            guard !current.isEmpty else { throw XiaohaCryptoError.invalidResponseFormat }
            if current.hasPrefix("{") || current.hasPrefix("[") || current.hasPrefix("\"") {
                guard let data = current.data(using: .utf8),
                      let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                    throw XiaohaCryptoError.invalidResponseFormat
                }
                if let dict = parsed as? [String: Any],
                   case .object(let obj) = JSONValue.from(any: dict) {
                    return obj
                }
                if let inner = parsed as? String {
                    current = stripBOMAndTrim(inner)
                    continue
                }
                throw XiaohaCryptoError.invalidResponseFormat
            } else {
                let decrypted = try decrypt(current, key: aesKey)
                current = stripBOMAndTrim(decrypted)
            }
        }
        throw XiaohaCryptoError.invalidResponseFormat
    }

    /**
     * 从 Scriptable 脚本文本提取电池编号 城市码 接口地址与协议密钥
     */
    static func parseScriptableConfig(from scriptText: String) -> ScriptableExtractedConfig {
        func extractConst(_ name: String) -> String? {
            let pattern = #"(?:const|let|var)\s+"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*['"]([^'"]+)['"]"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            let range = NSRange(location: 0, length: scriptText.utf16.count)
            guard let match = regex.firstMatch(in: scriptText, options: [], range: range),
                  let valRange = Range(match.range(at: 1), in: scriptText) else {
                return nil
            }
            return String(scriptText[valRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ScriptableExtractedConfig(
            batteryNo: extractConst("BATTERY"),
            cityCode: extractConst("CITY"),
            host: extractConst("HOST"),
            aesKey: extractConst("KEY"),
            signKey: extractConst("SIGN")
        )
    }

    private static func stripBOMAndTrim(_ text: String) -> String {
        var cleaned = text
        if cleaned.hasPrefix("\u{FEFF}") {
            cleaned.removeFirst()
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cryptAES128CBC(data: Data, keyData: Data, operation: CCOperation) throws -> Data {
        let bufferSize = data.count + kCCBlockSizeAES128
        var output = Data(count: bufferSize)
        var movedCount = 0
        let status = output.withUnsafeMutableBytes { outBytes in
            data.withUnsafeBytes { inBytes in
                keyData.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        operation,
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress,
                        kCCKeySizeAES128,
                        keyBytes.baseAddress,
                        inBytes.baseAddress,
                        data.count,
                        outBytes.baseAddress,
                        bufferSize,
                        &movedCount
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw XiaohaCryptoError.cryptoFailed
        }
        return output.prefix(movedCount)
    }
}
