import Foundation

enum SyncHelperError: LocalizedError, Equatable {
    case helperNotFound(String)
    case protocolError(String)
    case unclassifiedField(String)
    case remoteError(code: String, message: String)
    case unexpectedEOF

    var errorDescription: String? {
        switch self {
        case .helperNotFound(let p): "未找到多端同步辅助程序：\(p)"
        case .protocolError(let m): "同步辅助程序协议错误：\(m)"
        case .unclassifiedField(let m): "检测到未分类字段，已阻止有损同步写回，请先升级软件：\(m)"
        case .remoteError(let code, let m): "同步辅助程序错误 [\(code)]：\(m)"
        case .unexpectedEOF: "同步辅助程序连接意外中断。"
        }
    }
}

struct SyncHelperHello: Codable, Equatable, Sendable {
    let `protocol`: Int
    let helperVersion: String
    let goos: String
    let goarch: String
    let sqliteDriver: String
}

struct SyncHelperSQLiteProbe: Codable, Equatable, Sendable {
    let sqliteVersion: String
    let journalMode: String
    let dbPath: String
}

struct SyncHelperCanonicalResult: Codable, Equatable, Sendable {
    let canonicalJson: String
    let sha256: String
}

struct SyncHelperApplyWorkspaceResult: Codable, Equatable, Sendable {
    let workspaceJson: String
}

struct SyncHelperValidateResult: Codable, Equatable, Sendable {
    let valid: Bool
}

struct SyncHelperRPCErrorBody: Codable, Sendable {
    let code: String
    let message: String
}

struct SyncHelperRPCEnvelope<Payload: Decodable>: Decodable {
    let id: String
    let ok: Bool
    let payload: Payload?
    let error: SyncHelperRPCErrorBody?
}
