import CryptoKit
import Foundation

enum SyncCanonicalError: LocalizedError {
    case invalidJSON
    case nonFiniteNumber
    case unsupportedValue(String)

    var errorDescription: String? {
        switch self {
        case .invalidJSON: "无法解析同步 JSON 数据。"
        case .nonFiniteNumber: "同步 JSON 包含非有限数值。"
        case .unsupportedValue(let t): "不支持的同步 JSON 值类型：\(t)"
        }
    }
}

/// Swift-side RFC 8785 (JCS) canonical JSON encoder and native `.w2odata` bridge.
/// Only Swift reads/writes native `.w2odata` files; decoded UTF-8 JSON is exchanged with the Go helper.
enum SyncCanonicalCodec {
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalJSON(from rawJSON: Data) throws -> Data {
        let obj = try JSONSerialization.jsonObject(with: rawJSON, options: [.fragmentsAllowed])
        var out = ""
        try writeJCS(obj, into: &out)
        return Data(out.utf8)
    }

    static func encodeWorkspaceJSON(_ workspace: WorkspaceData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(workspace)
    }

    static func decodeWorkspaceJSON(_ data: Data) throws -> WorkspaceData {
        try JSONDecoder().decode(WorkspaceData.self, from: data)
    }

    static func exportWorkspaceJSON(from storageURL: URL) throws -> Data? {
        guard let workspace = try LocalWorkspaceRepository().load(from: storageURL) else {
            return nil
        }
        return try encodeWorkspaceJSON(workspace)
    }

    static func importWorkspaceJSON(_ data: Data, to storageURL: URL) throws -> WorkspaceData {
        let workspace = try decodeWorkspaceJSON(data)
        try LocalWorkspaceRepository().write(workspace, to: storageURL)
        return workspace
    }

    private static func writeJCS(_ value: Any, into out: inout String) throws {
        if value is NSNull {
            out.append("null")
            return
        }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                out.append(num.boolValue ? "true" : "false")
                return
            }
            let d = num.doubleValue
            guard d.isFinite else { throw SyncCanonicalError.nonFiniteNumber }
            if d == 0 {
                out.append("0")
            } else if d.rounded(.towardZero) == d, abs(d) < 9_007_199_254_740_992 {
                out.append(String(num.int64Value))
            } else {
                out.append(String(d))
            }
            return
        }
        if let s = value as? String {
            writeJCSString(s, into: &out)
            return
        }
        if let arr = value as? [Any] {
            out.append("[")
            for (idx, item) in arr.enumerated() {
                if idx > 0 { out.append(",") }
                try writeJCS(item, into: &out)
            }
            out.append("]")
            return
        }
        if let dict = value as? [String: Any] {
            let keys = dict.keys.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            out.append("{")
            for (idx, key) in keys.enumerated() {
                if idx > 0 { out.append(",") }
                writeJCSString(key, into: &out)
                out.append(":")
                try writeJCS(dict[key]!, into: &out)
            }
            out.append("}")
            return
        }
        throw SyncCanonicalError.unsupportedValue(String(describing: type(of: value)))
    }

    private static func writeJCSString(_ s: String, into out: inout String) {
        out.append("\"")
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x22: out.append("\\\"")
            case 0x5C: out.append("\\\\")
            case 0x08: out.append("\\b")
            case 0x0C: out.append("\\f")
            case 0x0A: out.append("\\n")
            case 0x0D: out.append("\\r")
            case 0x09: out.append("\\t")
            case 0x00..<0x20: out.append(String(format: "\\u%04x", scalar.value))
            default: out.unicodeScalars.append(scalar)
            }
        }
        out.append("\"")
    }
}
