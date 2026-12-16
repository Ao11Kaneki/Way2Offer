import AppKit
import SwiftUI

struct MultiDeviceSyncSection: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var sync: SyncCoordinator

    @State private var provider = "webdav"
    @State private var baseURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var remoteDir = "/Way2Offer/"
    @State private var folderPath = ""
    @State private var authMode = "passphrase"
    @State private var passphrase = ""
    @State private var recoveryKey = ""
    @State private var drillKey = ""
    @State private var rejoinKey = ""
    @State private var detailTab = ""
    @State private var probeNotice: String?
    @State private var probeOK = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(store.text("多端增量同步", "Multi-Device Sync"), systemImage: "arrow.triangle.2.circlepath.circle")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(stateLabel(sync.status.state))
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }

            if sync.status.enabled {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(sync.status.provider ?? "") · \(sync.status.remoteSummary ?? "")")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                    Text(store.text("Epoch \(sync.status.epoch ?? 1) · 待上传 \(sync.status.pendingCount) 项 · 冲突 \(sync.status.conflictCount) 项",
                                    "Epoch \(sync.status.epoch ?? 1) · Pending: \(sync.status.pendingCount) · Conflicts: \(sync.status.conflictCount)"))
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    if let deg = sync.status.degradedMode, !deg.isEmpty {
                        Text(deg).font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    if sync.status.pendingVerification == true {
                        Text(store.text("检测到外部 Agent 导入待核验，资料库发布已暂停，待办与便签继续同步。",
                                        "Pending external import verification: library publishing paused while tasks & notes keep syncing."))
                            .font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    if let err = sync.status.lastError ?? sync.errorMessage, !err.isEmpty {
                        Text(err).font(.system(size: 11)).foregroundStyle(.red)
                    }
                    if sync.status.state == "epoch_mismatch" {
                        HStack(spacing: 8) {
                            SecureField(store.text("新口令或恢复密钥（可选）", "New passphrase/key (optional)"), text: $rejoinKey).textFieldStyle(.roundedBorder)
                            Button(store.text("迁移并保留离线修改", "Rejoin & Merge")) {
                                run {
                                    let trimmed = rejoinKey.trimmingCharacters(in: .whitespacesAndNewlines)
                                    _ = try await sync.rejoinEpoch(
                                        passphrase: trimmed.hasPrefix("W2O-") ? "" : trimmed,
                                        recoveryKey: trimmed.hasPrefix("W2O-") ? trimmed : ""
                                    )
                                }
                            }.buttonStyle(DQButtonStyle(prominent: true)).disabled(sync.busy)
                        }
                    }
                    if let rk = sync.issuedRecoveryKey, !rk.isEmpty {
                        Text(store.text("恢复密钥（请妥善保存，仅展示一次）：\(rk)", "Recovery key (save once): \(rk)"))
                            .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    }
                    if !sync.conflicts.isEmpty {
                        SyncConflictSectionView(conflicts: sync.conflicts)
                    }
                }
                HStack(spacing: 8) {
                    Button(store.text("立即同步", "Sync Now")) { run { _ = try await sync.syncNow() } }
                        .buttonStyle(DQButtonStyle(prominent: true)).disabled(sync.busy)
                    Button(sync.status.paused ? store.text("继续同步", "Resume") : store.text("暂停同步", "Pause")) {
                        run { try await sync.togglePause() }
                    }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                    Button(store.text("断开连接", "Disconnect")) { run { try await sync.disconnect() } }
                        .buttonStyle(DQButtonStyle()).disabled(sync.busy)
                }
                HStack(spacing: 8) {
                    Button(store.text("设备管理", "Devices")) {
                        detailTab = detailTab == "devices" ? "" : "devices"
                        if detailTab == "devices" { Task { await sync.refreshDevices() } }
                    }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                    Button(store.text("同步历史", "History")) {
                        detailTab = detailTab == "history" ? "" : "history"
                        if detailTab == "history" { Task { await sync.refreshHistory() } }
                    }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                    Button(store.text("恢复演练与快照", "Drill & Snapshot")) {
                        detailTab = detailTab == "tools" ? "" : "tools"
                    }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                }
                if detailTab == "devices" {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(sync.devices) { d in
                            Text("\(d.deviceID)\(d.isSelf ? " (本机)" : "") · seq \(d.appliedSeq)/\(d.seenHead)")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                        }
                    }.padding(8).background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                } else if detailTab == "history" {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(sync.history.prefix(10)) { h in
                            Text(h.ok ? "↑\(h.pushedTxs) ↓\(h.pulledTxs) · \(h.requests)req · \(h.durationMs)ms" : "ERR \(h.errorCode ?? "")")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(h.ok ? DQStyle.secondary : .red)
                        }
                    }.padding(8).background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                } else if detailTab == "tools" {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            SecureField(store.text("恢复密钥（W2O-...）或留空", "Recovery key or empty"), text: $drillKey).textFieldStyle(.roundedBorder)
                            Button(store.text("隔离恢复演练", "Recovery Drill")) {
                                run {
                                    let v = drillKey.trimmingCharacters(in: .whitespacesAndNewlines)
                                    _ = try await sync.runRecoveryDrill(
                                        passphrase: v.hasPrefix("W2O-") ? "" : v,
                                        recoveryKey: v.hasPrefix("W2O-") ? v : ""
                                    )
                                }
                            }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                            Button(store.text("生成快照", "Snapshot")) { run { _ = try await sync.createSnapshot() } }
                                .buttonStyle(DQButtonStyle()).disabled(sync.busy)
                        }
                        if let drill = sync.lastDrillResult {
                            Text(store.text("演练通过（\(drill.usedKeyType) · epoch \(drill.epoch) · \(drill.durationMs)ms）：任务 \(drill.taskCount) · 题库 \(drill.questionCount) · 面试 \(drill.sessionCount)",
                                            "Drill OK (\(drill.usedKeyType), epoch \(drill.epoch)): \(drill.taskCount) tasks, \(drill.questionCount) Qs, \(drill.sessionCount) sessions"))
                                .font(.system(size: 10)).foregroundStyle(.green)
                        }
                    }.padding(8).background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                }
            } else {
                Picker("", selection: $provider) {
                    Text("WebDAV").tag("webdav")
                    Text(store.text("同步文件夹", "Sync Folder")).tag("folder")
                }.pickerStyle(.segmented).labelsHidden()

                if provider == "webdav" {
                    syncField(store.text("WebDAV 服务器地址（必填）", "WebDAV URL (required)")) {
                        TextField("https://dav.example.com/dav", text: $baseURL).textFieldStyle(.roundedBorder)
                    }
                    HStack(spacing: 8) {
                        syncField(store.text("WebDAV 用户名", "WebDAV Username")) {
                            TextField(store.text("网盘 WebDAV 账号", "WebDAV username"), text: $username).textFieldStyle(.roundedBorder)
                        }
                        syncField(store.text("WebDAV 应用密码", "WebDAV App Password")) {
                            SecureField(store.text("网盘应用密码（非加密口令）", "WebDAV password"), text: $password).textFieldStyle(.roundedBorder)
                        }
                    }
                    syncField(store.text("远程同步目录（各端须一致）", "Remote Folder (same on all devices)")) {
                        TextField(store.text("/Way2Offer/（留空或 / 为根目录）", "/Way2Offer/ (or / for root)"), text: $remoteDir).textFieldStyle(.roundedBorder)
                    }
                } else {
                    syncField(store.text("同步目录路径（须在业务目录之外）", "Sync folder path (outside data dir)")) {
                        HStack(spacing: 8) {
                            TextField(store.text("同步目录路径", "Sync folder path"), text: $folderPath).textFieldStyle(.roundedBorder)
                            Button(store.text("选择…", "Choose…")) { pickFolder() }.buttonStyle(DQButtonStyle())
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(authMode == "passphrase"
                             ? store.text("端到端加密口令（必填，各端一致）", "Encryption Passphrase (required)")
                             : store.text("恢复密钥（忘记口令加入已有仓库时填）", "Recovery Key (to join without passphrase)"))
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        Spacer()
                        Picker("", selection: $authMode) {
                            Text(store.text("加密口令", "Passphrase")).tag("passphrase")
                            Text(store.text("恢复密钥", "Recovery Key")).tag("recovery")
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    if authMode == "passphrase" {
                        SecureField(store.text("≥6 位，新建或加入仓库均填此项", "≥6 chars, same across devices"), text: $passphrase)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("W2O-XXXX-XXXX-...", text: $recoveryKey)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                if let msg = probeNotice ?? sync.errorMessage {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(sync.errorMessage != nil || !probeOK ? .red : .green)
                }
                HStack(spacing: 8) {
                    Button(store.text("测试连接", "Test")) {
                        let input = makeInput()
                        run {
                            let p = try await sync.testConnection(input)
                            probeOK = p.ok
                            probeNotice = p.ok ? store.text("连接正常（\(p.latencyMs)ms）", "Connected (\(p.latencyMs)ms)") : (p.error ?? "失败")
                        }
                    }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                    Button(store.text("首次连接预览", "Preview Connect")) {
                        let input = makeInput()
                        run { _ = try await sync.previewConnect(input) }
                    }.buttonStyle(DQButtonStyle(prominent: true)).disabled(sync.busy)
                }
                if let prev = sync.lastPreview {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(prev.mode == "init_empty"
                             ? store.text("将初始化新加密仓库（本地任务 \(prev.localTaskCount) 条）", "Will initialize new encrypted repo (\(prev.localTaskCount) local tasks)")
                             : store.text("将加入已有仓库 \(prev.repoID ?? "")", "Will join repo \(prev.repoID ?? "")"))
                            .font(.system(size: 11))
                        HStack(spacing: 8) {
                            Button(store.text("确认合并连接", "Confirm & Connect")) {
                                run { _ = try await sync.confirmConnect(previewID: prev.previewID) }
                            }.buttonStyle(DQButtonStyle(prominent: true)).disabled(sync.busy)
                            Button(store.text("取消", "Cancel")) { sync.lastPreview = nil }.buttonStyle(DQButtonStyle())
                        }
                    }.padding(10).background(DQStyle.hover.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(18)
        .font(.system(size: 13))
        .dqCard(radius: 12)
    }

    private func syncField<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            content()
        }
    }

    private func makeInput() -> SyncConnectInput {
        SyncConnectInput(
            provider: provider,
            baseURL: baseURL,
            username: username,
            password: password,
            remoteDir: remoteDir,
            folderPath: folderPath,
            passphrase: authMode == "passphrase" ? passphrase : "",
            recoveryKey: authMode == "recovery" ? recoveryKey : ""
        )
    }

    private func run(_ block: @escaping @MainActor () async throws -> Void) {
        probeNotice = nil
        probeOK = false
        Task { @MainActor in
            do { try await block() } catch { sync.errorMessage = error.localizedDescription }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { folderPath = url.path }
    }

    private func stateLabel(_ state: String) -> String {
        switch state {
        case "synced": store.text("已同步", "Synced")
        case "checking": store.text("检查中", "Checking")
        case "offline_pending": store.text("离线待发送", "Pending")
        case "pending_verification": store.text("待核验", "Pending verification")
        case "conflict": store.text("需解决冲突", "Conflict")
        case "auth_required": store.text("需重新授权", "Auth required")
        case "upgrade_required": store.text("需升级版本", "Upgrade required")
        case "epoch_mismatch": store.text("需重新核对 Epoch", "Epoch mismatch")
        case "quota_exceeded": store.text("空间不足", "Quota exceeded")
        case "paused": store.text("已暂停", "Paused")
        default: store.text("未连接", "Disconnected")
        }
    }
}
