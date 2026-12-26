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
    @State private var confirmDisconnect = false
    @State private var copiedRecoveryKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(store.text("多端增量同步", "Multi-Device Sync"), systemImage: "arrow.triangle.2.circlepath.circle")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(stateLabel(sync.status.state))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(stateTint(sync.status.state))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(stateTint(sync.status.state).opacity(0.13), in: Capsule())
            }

            if sync.status.enabled {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(sync.status.provider ?? "") · \(sync.status.remoteSummary ?? "")")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                    Text(store.text("Epoch \(sync.status.epoch ?? 1) · 待上传 \(sync.status.pendingCount) 项 · 冲突 \(sync.status.conflictCount) 项",
                                    "Epoch \(sync.status.epoch ?? 1) · Pending: \(sync.status.pendingCount) · Conflicts: \(sync.status.conflictCount)"))
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    if let deg = sync.status.degradedMode, !deg.isEmpty {
                        Text(deg).font(.system(size: 11)).foregroundStyle(DQStyle.warning)
                    }
                    if sync.status.pendingVerification == true {
                        Text(store.text("检测到外部 Agent 导入待核验，资料库发布已暂停，待办与便签继续同步。",
                                        "Pending external import verification: library publishing paused while tasks & notes keep syncing."))
                            .font(.system(size: 11)).foregroundStyle(DQStyle.warning)
                    }
                    if let err = sync.status.lastError ?? sync.errorMessage, !err.isEmpty {
                        Text(err).font(.system(size: 11)).foregroundStyle(DQStyle.danger)
                    }
                    if sync.status.state == "epoch_mismatch" {
                        HStack(spacing: 8) {
                            SecureField(store.text("新口令或恢复密钥", "New passphrase/key"), text: $rejoinKey).dqInput()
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
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(store.text("请妥善保存恢复密钥（仅展示一次）", "Save your recovery key (shown once)"))
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.ink)
                                Spacer()
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(rk, forType: .string)
                                    copiedRecoveryKey = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copiedRecoveryKey = false }
                                } label: {
                                    Label(copiedRecoveryKey ? store.text("已复制", "Copied") : store.text("复制", "Copy"),
                                          systemImage: copiedRecoveryKey ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(DQButtonStyle())
                            }
                            Text(rk)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(DQStyle.ink)
                                .textSelection(.enabled)
                        }
                        .padding(10)
                        .background(DQStyle.warning.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.warning.opacity(0.4)))
                    }
                    if !sync.conflicts.isEmpty {
                        SyncConflictSectionView(conflicts: sync.conflicts)
                    }
                }
                DQFlowLayout(spacing: 8, lineSpacing: 8) {
                    Button(store.text("立即同步", "Sync Now")) { run { _ = try await sync.syncNow() } }
                        .buttonStyle(DQButtonStyle()).disabled(sync.busy)
                    Button(sync.status.paused ? store.text("继续同步", "Resume") : store.text("暂停同步", "Pause")) {
                        run { try await sync.togglePause() }
                    }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                    Button(store.text("断开连接", "Disconnect")) { confirmDisconnect = true }
                        .buttonStyle(DQButtonStyle(destructive: true)).disabled(sync.busy)
                }
                DQFlowLayout(spacing: 8, lineSpacing: 8) {
                    detailTabButton("devices", title: store.text("设备管理", "Devices")) {
                        Task { await sync.refreshDevices() }
                    }
                    detailTabButton("history", title: store.text("同步历史", "History")) {
                        Task { await sync.refreshHistory() }
                    }
                    detailTabButton("tools", title: store.text("恢复演练与快照", "Drill & Snapshot"))
                }
                if detailTab == "devices" {
                    VStack(alignment: .leading, spacing: 4) {
                        if sync.devices.isEmpty {
                            Text(store.text("暂无设备记录", "No devices"))
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        } else {
                            ForEach(sync.devices) { d in
                                Text("\(d.deviceID)\(d.isSelf ? " (本机)" : "") · seq \(d.appliedSeq)/\(d.seenHead)")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line))
                } else if detailTab == "history" {
                    VStack(alignment: .leading, spacing: 4) {
                        if sync.history.isEmpty {
                            Text(store.text("暂无同步历史", "No sync history"))
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        } else {
                            ForEach(sync.history.prefix(10)) { h in
                                Text(h.ok ? "↑\(h.pushedTxs) ↓\(h.pulledTxs) · \(h.requests)req · \(h.durationMs)ms" : "ERR \(h.errorCode ?? "")")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(h.ok ? DQStyle.secondary : DQStyle.danger)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line))
                } else if detailTab == "tools" {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            SecureField(store.text("恢复密钥（W2O-...）或留空", "Recovery key or empty"), text: $drillKey).dqInput()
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
                                .font(.system(size: 11)).foregroundStyle(DQStyle.success)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line))
                }
            } else {
                DQSegmented(
                    selection: $provider,
                    options: [("webdav", "WebDAV"), ("folder", store.text("同步文件夹", "Sync Folder"))],
                    fill: true
                )

                if provider == "webdav" {
                    syncField(store.text("WebDAV 地址", "WebDAV URL")) {
                        TextField("https://dav.example.com/dav", text: $baseURL).dqInput()
                    }
                    HStack(spacing: 8) {
                        syncField(store.text("用户名", "Username")) {
                            TextField(store.text("用户名", "Username"), text: $username).dqInput()
                        }
                        syncField(store.text("应用密码", "App Password")) {
                            SecureField(store.text("应用密码", "App Password"), text: $password).dqInput()
                        }
                    }
                    syncField(store.text("远程目录", "Remote Folder")) {
                        TextField("/Way2Offer/", text: $remoteDir).dqInput()
                    }
                } else {
                    syncField(store.text("同步目录", "Sync Folder")) {
                        HStack(spacing: 8) {
                            TextField(store.text("同步目录路径", "Sync folder path"), text: $folderPath).dqInput()
                            Button(store.text("选择…", "Choose…")) { pickFolder() }.buttonStyle(DQButtonStyle())
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(authMode == "passphrase"
                             ? store.text("加密口令", "Passphrase")
                             : store.text("恢复密钥", "Recovery Key"))
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        Spacer()
                        DQSegmented(
                            selection: $authMode,
                            options: [
                                ("passphrase", store.text("加密口令", "Passphrase")),
                                ("recovery", store.text("恢复密钥", "Recovery Key"))
                            ]
                        )
                    }
                    if authMode == "passphrase" {
                        SecureField(store.text("至少 6 位", "≥6 chars"), text: $passphrase)
                            .dqInput()
                    } else {
                        SecureField("W2O-XXXX-XXXX-...", text: $recoveryKey)
                            .dqInput()
                    }
                }
                if let msg = probeNotice ?? sync.errorMessage {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(sync.errorMessage != nil || !probeOK ? DQStyle.danger : DQStyle.success)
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
                    }.buttonStyle(DQButtonStyle(prominent: sync.lastPreview == nil)).disabled(sync.busy)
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
        .confirmationDialog(
            store.text("断开多端同步连接？", "Disconnect multi-device sync?"),
            isPresented: $confirmDisconnect,
            titleVisibility: .visible
        ) {
            Button(store.text("确认断开", "Disconnect"), role: .destructive) {
                run { try await sync.disconnect() }
            }
            Button(store.text("取消", "Cancel"), role: .cancel) { }
        } message: {
            Text(store.text("本地所有学习数据、知识库与便签都会完整保留，仅停止与远端同步。",
                            "All local tasks, library data, and notes will be preserved; only remote sync stops."))
        }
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

    private func detailTabButton(_ id: String, title: String, onOpen: (() -> Void)? = nil) -> some View {
        let active = detailTab == id
        return Button(title) {
            detailTab = active ? "" : id
            if !active { onOpen?() }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? DQStyle.accent : DQStyle.ink)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(active ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? DQStyle.accent.opacity(0.45) : DQStyle.line))
        .disabled(sync.busy)
    }

    private func stateTint(_ state: String) -> Color {
        switch state {
        case "synced": DQStyle.success
        case "conflict", "auth_required", "epoch_mismatch", "quota_exceeded": DQStyle.danger
        case "offline_pending", "pending_verification", "upgrade_required": DQStyle.warning
        default: DQStyle.secondary
        }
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
