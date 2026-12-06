import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var loginItem = LoginItemSettings()
    @State private var showExportSheet = false
    @State private var pendingImportBundle: (url: URL, inspection: UnifiedBackupInspection)?
    @State private var pendingLegacyRestoreURL: URL?
    @State private var backupError: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(title: store.text("设置", "Settings"), subtitle: store.text("通用、存储与模拟面试", "General, storage and interview")) {
                    QuickNoteEntryButton()
                }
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
                    } else if loginItem.state == .unavailable {
                        Text(store.text("请安装到应用程序后使用", "Available in the installed app"))
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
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
                            Label(store.text("学习工作区与统一备份", "Workspace Storage & Unified Backup"), systemImage: "externaldrive")
                            Spacer()
                            Button(store.text("更改…", "Change…")) {
                                if let folder = store.chooseStorageFolder() {
                                    do { try noteStore.relocate(to: folder) } catch { backupError = error.localizedDescription }
                                }
                            }
                            .buttonStyle(DQButtonStyle())
                        }
                        Text(store.text(
                            "支持将学习工作区、随手便签、面试知识库与全部练习痕迹统一导出为 .w2obackup 备份包（不含钥匙串密钥），或从备份一键恢复。",
                            "Export your learning workspace, quick notes, interview library and history into one .w2obackup archive (without Keychain API keys), or restore from any backup."
                        ))
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        HStack(alignment: .top, spacing: 10) {
                            Text(store.storageURL.deletingLastPathComponent().path)
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button { store.revealStorage() } label: {
                                Image(systemName: "arrow.up.forward.square")
                            }.buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                                .help(store.text("在 Finder 中显示", "Show in Finder"))
                        }
                        HStack(spacing: 8) {
                            Button(store.text("导出统一备份…", "Export Full Backup…")) { showExportSheet = true }
                                .buttonStyle(DQButtonStyle(prominent: true))
                            Button(store.text("导入 / 恢复备份…", "Import / Restore…")) { pickBackupToImport() }
                                .buttonStyle(DQButtonStyle())
                            Button(store.text("仅导出 JSON…", "Export JSON…")) { _ = store.exportBackupWithPanel() }
                                .buttonStyle(DQButtonStyle())
                            Button(store.text("打开自动备份", "Open Backups")) { store.revealBackups() }
                                .buttonStyle(DQButtonStyle())
                        }
                    }.padding(18)
                }.font(.system(size: 13)).dqCard(radius: 12)
                InterviewPreferencesView()
            }.padding(.horizontal, 22).padding(.vertical, 16).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            loginItem.refresh()
            scrollToAIModelIfRequested(proxy)
        }
        .onChange(of: interview.scrollToAIModelSettings) { _, requested in
            if requested { scrollToAIModelIfRequested(proxy) }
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
        panel.message = store.text(
            "选择统一备份（.w2obackup / .zip）或单文件工作区备份（.json / .w2odata / .cddata / .dqdata）。",
            "Choose a unified backup (.w2obackup / .zip) or a single-file workspace backup (.json / .w2odata / .cddata / .dqdata)."
        )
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

    private func scrollToAIModelIfRequested(_ proxy: ScrollViewProxy) {
        guard interview.scrollToAIModelSettings else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo("settings-ai-model", anchor: .top)
            }
            interview.scrollToAIModelSettings = false
        }
    }
}
