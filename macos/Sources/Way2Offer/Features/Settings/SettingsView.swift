import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case general
    case library
    case interview
    case sync

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: "gearshape"
        case .library: "books.vertical"
        case .interview: "bubble.left.and.bubble.right"
        case .sync: "arrow.triangle.2.circlepath.circle"
        }
    }

    @MainActor
    func title(in store: QuotaStore) -> String {
        switch self {
        case .general: store.text("常规", "General")
        case .library: store.text("知识库", "Library")
        case .interview: store.text("模拟面试", "Interview")
        case .sync: store.text("多端同步", "Multi-Device Sync")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var sync: SyncCoordinator
    @EnvironmentObject private var updates: AppUpdateStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var loginItem = LoginItemSettings()
    @State private var selectedCategory: SettingsCategory = .general
    @State private var showExportSheet = false
    @State private var pendingImportBundle: (url: URL, inspection: UnifiedBackupInspection)?
    @State private var pendingLegacyRestoreURL: URL?
    @State private var backupError: String?

    var body: some View {
        HStack(spacing: 0) {
            settingsSidebar
            Rectangle().fill(DQStyle.line).frame(width: 1).ignoresSafeArea(edges: .top)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        PageHeader(title: selectedCategory.title(in: store))
                        switch selectedCategory {
                        case .general:
                            generalSection
                            versionSection
                        case .library:
                            InterviewPreferencesView(section: .library)
                        case .interview:
                            InterviewPreferencesView(section: .interview)
                        case .sync:
                            MultiDeviceSyncSection()
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 680, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear {
                    loginItem.refresh()
                    scrollToAIModelIfRequested(proxy)
                }
                .onChange(of: interview.scrollToAIModelSettings) { _, requested in
                    if requested { scrollToAIModelIfRequested(proxy) }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { loginItem.refresh() } }
        .alert(store.text("开机自启设置失败", "Login item error"), isPresented: Binding(
            get: { loginItem.error != nil }, set: { if !$0 { loginItem.error = nil } })) {
                Button(store.text("好", "OK")) { loginItem.error = nil }
        } message: { Text(loginItem.error ?? "") }
        .alert(store.text("备份操作失败", "Backup error"), isPresented: Binding(
            get: { backupError != nil }, set: { if !$0 { backupError = nil } })) {
                Button(store.text("好", "OK")) { backupError = nil }
        } message: { Text(backupError ?? "") }
        .alert(store.text("确认恢复学习工作区备份？", "Restore workspace backup?"), isPresented: Binding(
            get: { pendingLegacyRestoreURL != nil }, set: { if !$0 { pendingLegacyRestoreURL = nil } })) {
                Button(store.text("取消", "Cancel"), role: .cancel) { pendingLegacyRestoreURL = nil }
                Button(store.text("确认恢复", "Restore"), role: .destructive) {
                    guard let url = pendingLegacyRestoreURL else { return }
                    pendingLegacyRestoreURL = nil
                    do {
                        try store.restoreWorkspaceBackup(from: url)
                        interview.notice = store.text("已恢复学习工作区备份。", "Workspace backup restored.")
                    } catch {
                        backupError = error.localizedDescription
                    }
                }
        } message: {
            Text(store.text("恢复前会自动备份当前学习数据。是否用所选文件覆盖当前学习工作区？",
                            "Your current learning data will be backed up first. Replace the current workspace with the selected file?"))
        }
        .sheet(isPresented: $showExportSheet) {
            UnifiedBackupExportSheet()
        }
        .sheet(isPresented: Binding(
            get: { pendingImportBundle != nil },
            set: { if !$0 { pendingImportBundle = nil } }
        )) {
            if let pending = pendingImportBundle {
                UnifiedBackupImportSheet(archiveURL: pending.url, inspection: pending.inspection)
            }
        }
    }

    private var settingsSidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(store.text("设置", "Settings"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(DQStyle.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 18)
                .padding(.bottom, 8)
            ForEach(SettingsCategory.allCases) { category in
                SettingsSidebarRow(
                    icon: category.icon,
                    title: category.title(in: store),
                    badge: categoryBadge(category),
                    active: selectedCategory == category,
                    action: { selectedCategory = category }
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(width: 172)
        .frame(maxHeight: .infinity)
        .background(DQStyle.surface.opacity(0.45))
    }

    private var generalSection: some View {
        VStack(spacing: 0) {
            HStack {
                Label(store.text("开机自启", "Launch at login"), systemImage: "power")
                Spacer()
                Toggle("", isOn: Binding(get: { loginItem.enabled }, set: { loginItem.setEnabled($0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .disabled(loginItem.state == .unavailable)
                    .accessibilityLabel(store.text("开机自启", "Launch at login"))
            }.padding(18)
            if loginItem.state == .approvalRequired {
                Button(store.text("在系统设置中允许", "Allow in System Settings")) { loginItem.openSystemSettings() }
                    .buttonStyle(.plain).foregroundStyle(DQStyle.accent).font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 18).padding(.bottom, 14)
            }
            Divider().padding(.horizontal, 18)
            HStack {
                Label(store.text("语言", "Language"), systemImage: "character.bubble")
                Spacer()
                Picker("", selection: Binding(get: { store.language }, set: { store.setLanguage($0) })) {
                    Text("简体中文").tag(AppLanguage.chinese)
                    Text("English").tag(AppLanguage.english)
                }.labelsHidden().pickerStyle(.menu).frame(width: 130)
            }.padding(18)
            Divider().padding(.horizontal, 18)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(store.text("学习工作区与统一备份", "Workspace & Backup"), systemImage: "externaldrive")
                    Spacer()
                    Button(store.text("更改…", "Change…")) {
                        if let folder = store.chooseStorageFolder() {
                            do { try noteStore.relocate(to: folder) } catch { backupError = error.localizedDescription }
                        }
                    }
                    .buttonStyle(DQButtonStyle())
                }
                HStack(alignment: .top, spacing: 10) {
                    Text(store.storageURL.deletingLastPathComponent().path)
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { store.revealStorage() } label: {
                        Image(systemName: "arrow.up.forward.square")
                    }.buttonStyle(DQIconButtonStyle())
                        .help(store.text("在 Finder 中显示", "Show in Finder"))
                }
                DQFlowLayout(spacing: 8, lineSpacing: 8) {
                    Button(store.text("导出统一备份…", "Export Full Backup…")) { showExportSheet = true }
                        .buttonStyle(DQButtonStyle())
                    Button(store.text("导入 / 恢复备份…", "Import / Restore…")) { pickBackupToImport() }
                        .buttonStyle(DQButtonStyle())
                    Button(store.text("仅导出 JSON…", "Export JSON…")) { _ = store.exportBackupWithPanel() }
                        .buttonStyle(DQButtonStyle())
                    Button(store.text("打开自动备份", "Open Backups")) { store.revealBackups() }
                        .buttonStyle(DQButtonStyle())
                }
            }.padding(18)
        }.font(.system(size: 13)).dqCard(radius: 12)
    }

    private func pickBackupToImport() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: UnifiedBackupArchive.fileExtension),
            .zip,
            .json,
            UTType(filenameExtension: "w2odata"),
            UTType(filenameExtension: "cddata"),
            UTType(filenameExtension: "dqdata")
        ].compactMap { $0 }
        panel.directoryURL = store.backupsFolderURL
        panel.prompt = store.text("选择备份", "Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let ext = url.pathExtension.lowercased()
        if ext == UnifiedBackupArchive.fileExtension || ext == "zip" {
            do {
                let inspection = try UnifiedBackupArchive.inspectBundle(at: url)
                pendingImportBundle = (url: url, inspection: inspection)
            } catch {
                backupError = error.localizedDescription
            }
        } else {
            pendingLegacyRestoreURL = url
        }
    }

    private func categoryBadge(_ category: SettingsCategory) -> Int {
        switch category {
        case .general: updates.hasBadge ? 1 : 0
        case .sync: sync.status.attentionCount
        case .library, .interview: 0
        }
    }

    private var versionSection: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Way2Offer v\(updates.currentVersion)")
                        .font(.system(size: 13, weight: .semibold))
                    if updates.hasUpdate, let latest = updates.info?.latestVersion {
                        Text("v\(latest)")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(DQStyle.soft, in: Capsule())
                    }
                    Spacer()
                }
                DQFlowLayout(spacing: 8, lineSpacing: 8) {
                    Button {
                        Task {
                            let res = await updates.checkForUpdates(manual: true, language: store.language)
                            if let msg = res.message {
                                store.postToast(msg, kind: res.ok ? .success : .failure)
                            }
                        }
                    } label: {
                        Label(updates.checking ? store.text("检查中…", "Checking…") : store.text("检查更新", "Check updates"),
                              systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(DQButtonStyle())
                    .disabled(updates.checking)

                    if updates.hasUpdate {
                        Button(store.text("查看更新", "View update")) {
                            updates.showModal = true
                        }
                        .buttonStyle(DQButtonStyle())
                    }

                    if updates.hasBadge {
                        Button(store.text("忽略此版本", "Ignore")) {
                            updates.ignoreCurrentUpdate()
                        }
                        .buttonStyle(DQButtonStyle())
                    }
                }
            }
            .padding(18)
            Divider().padding(.horizontal, 18)
            HStack {
                Text(store.text("新版本弹窗提醒", "Update pop-up"))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { !updates.suppressPopup },
                    set: { updates.suppressPopup = !$0 }
                ))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .accessibilityLabel(store.text("新版本弹窗提醒", "Update pop-up"))
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .font(.system(size: 13))
        .dqCard(radius: 12)
    }

    private func scrollToAIModelIfRequested(_ proxy: ScrollViewProxy) {
        guard interview.scrollToAIModelSettings else { return }
        selectedCategory = .interview
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo("settings-ai-model", anchor: .top)
            }
            interview.scrollToAIModelSettings = false
        }
    }
}

private struct SettingsSidebarRow: View {
    let icon: String
    let title: String
    var badge: Int = 0
    let active: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? DQStyle.accent : DQStyle.secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? DQStyle.accent : DQStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.accent.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(active ? DQStyle.soft : (hovering ? DQStyle.hover : Color.clear), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
