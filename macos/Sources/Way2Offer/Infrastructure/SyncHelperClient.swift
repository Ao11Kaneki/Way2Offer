import Foundation

/// Manages a length-prefixed stdio JSON-RPC session with the bundled `way2offer-sync-helper`.
/// All mutable I/O state is protected by `lock`, so RPC calls may run safely on a background serial queue.
final class SyncHelperClient: @unchecked Sendable {
    static let protocolVersion = 1
    static let maxFrameBytes = 16 * 1024 * 1024

    static var bundledHelperURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/way2offer-sync-helper")
    }

    private let process: Process
    private let stdinHandle: FileHandle
    private let stdoutHandle: FileHandle
    private let lock = NSLock()
    private let closeLock = NSLock()
    private let exitedSemaphore = DispatchSemaphore(value: 0)
    private var isClosed: Bool = false
    private var nextID: Int = 1

    init(executableURL: URL = SyncHelperClient.bundledHelperURL) throws {
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw SyncHelperError.helperNotFound(executableURL.path)
        }
        let proc = Process()
        proc.executableURL = executableURL
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        let sem = exitedSemaphore
        proc.terminationHandler = { _ in sem.signal() }
        try proc.run()
        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outPipe.fileHandleForReading
    }

    deinit {
        close()
    }

    func hello(protocolVersion: Int = SyncHelperClient.protocolVersion) throws -> SyncHelperHello {
        try call(method: "hello", payload: ["protocol": protocolVersion])
    }

    func sqliteProbe(dbPath: String) throws -> SyncHelperSQLiteProbe {
        try call(method: "sqlite_probe", payload: ["dbPath": dbPath])
    }

    func canonicalizeWorkspace(json: String) throws -> SyncHelperCanonicalResult {
        try call(method: "canonicalize_workspace", payload: ["workspaceJson": json])
    }

    func applyWorkspace(canonicalJSON: String, localWorkspaceJSON: String, forSwift: Bool) throws -> SyncHelperApplyWorkspaceResult {
        try call(method: "apply_workspace", payload: [
            "canonicalJson": canonicalJSON,
            "localWorkspaceJson": localWorkspaceJSON,
            "forSwift": forSwift
        ])
    }

    func canonicalizeQuickNotes(json: String) throws -> SyncHelperCanonicalResult {
        try call(method: "canonicalize_quick_notes", payload: ["quickNotesJson": json])
    }

    func canonicalizeLibrary(directoryURL: URL) throws -> SyncHelperCanonicalResult {
        try call(method: "canonicalize_library", payload: ["libraryDir": directoryURL.path])
    }

    func validateDocument(entity: String, json: String) throws -> SyncHelperValidateResult {
        try call(method: "validate_document", payload: ["entity": entity, "documentJson": json])
    }

    func shutdown() {
        // Avoid blocking the caller if an RPC is currently waiting on network I/O;
        // terminating the helper immediately interrupts the pipe and lets Go exit cleanly.
        if lock.try() {
            defer { lock.unlock() }
            _ = try? callRawLocked(method: "shutdown", payload: nil)
        }
        close()
    }

    func close() {
        closeLock.lock()
        if isClosed {
            closeLock.unlock()
            return
        }
        isClosed = true
        closeLock.unlock()

        try? stdinHandle.close()
        if process.isRunning {
            process.terminate()
        }
        // Avoid Foundation's Process.waitUntilExit() CFRunLoop race when launching off-main.
        if exitedSemaphore.wait(timeout: .now() + .seconds(2)) == .timedOut, process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            _ = exitedSemaphore.wait(timeout: .now() + .seconds(1))
        }
    }

    func call<R: Decodable>(method: String, payload: [String: Any]?) throws -> R {
        let data = try callRaw(method: method, payload: payload)
        let env = try JSONDecoder().decode(SyncHelperRPCEnvelope<R>.self, from: data)
        if !env.ok {
            let code = env.error?.code ?? "UNKNOWN"
            let msg = env.error?.message ?? "unknown error"
            if code == "UNCLASSIFIED_FIELD" {
                throw SyncHelperError.unclassifiedField(msg)
            }
            throw SyncHelperError.remoteError(code: code, message: msg)
        }
        guard let result = env.payload else {
            throw SyncHelperError.protocolError("missing payload for \(method)")
        }
        return result
    }

    private func callRaw(method: String, payload: [String: Any]?) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        return try callRawLocked(method: method, payload: payload)
    }

    private func callRawLocked(method: String, payload: [String: Any]?) throws -> Data {
        let id = String(nextID)
        nextID += 1
        var req: [String: Any] = ["id": id, "method": method]
        if let payload { req["payload"] = payload }
        let body = try JSONSerialization.data(withJSONObject: req)
        try writeFrame(body)
        return try readFrame()
    }

    private func writeFrame(_ payload: Data) throws {
        guard !payload.isEmpty, payload.count <= Self.maxFrameBytes else {
            throw SyncHelperError.protocolError("invalid frame length \(payload.count)")
        }
        var len = UInt32(payload.count).bigEndian
        let header = Data(bytes: &len, count: 4)
        try stdinHandle.write(contentsOf: header)
        try stdinHandle.write(contentsOf: payload)
    }

    private func readFrame() throws -> Data {
        let header = try readExact(4)
        let length = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian })
        guard length > 0, length <= Self.maxFrameBytes else {
            throw SyncHelperError.protocolError("invalid incoming frame length \(length)")
        }
        return try readExact(length)
    }

    private func readExact(_ count: Int) throws -> Data {
        var collected = Data()
        collected.reserveCapacity(count)
        while collected.count < count {
            guard let chunk = try stdoutHandle.read(upToCount: count - collected.count), !chunk.isEmpty else {
                throw SyncHelperError.unexpectedEOF
            }
            collected.append(chunk)
        }
        return collected
    }
}
