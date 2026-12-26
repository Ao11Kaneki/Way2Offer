import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct UnifiedBackupExportSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @Environment(\.dismiss) private var dismiss

    @State private var options = UnifiedBackupOptions.full
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("导出统一全量备份（.w2obackup）", "Export Full Backup (.w2obackup)"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }

            VStack(alignment: .leading, spacing: 10) {
                backupToggle(store.text("学习工作区（目标、任务、打卡历史与备注）", "Learning Workspace (goals, tasks, history, notes)"), isOn: $options.includeWorkspace)
                backupToggle(store.text("随手便签（quick-notes.json）", "Quick Notes (quick-notes.json)"), isOn: $options.includeQuickNotes)
                backupToggle(store.text("个人面试知识库与全部练习/复盘痕迹", "Interview Knowledge Base & Practice History"), isOn: $options.includeInterviewLibrary)
                backupToggle(store.text("界面外观与 AI 服务商配置（不含 API 密钥）", "Appearance & AI Provider Profiles (no API keys)"), isOn: $options.includePreferences)
                Divider()
                backupToggle(store.text("脱敏导出（排除个人简历，隐藏严格脱敏经历的公司名与文档）", "Sanitized export (omit resumes & redact strict-confidentiality experiences)"), isOn: $options.excludeSensitive)
                    .disabled(!options.includeInterviewLibrary)
                    .opacity(options.includeInterviewLibrary ? 1 : 0.5)
            }
            .font(.system(size: 13))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dqCard(radius: 10)

            if let errorMessage {
                FieldError(message: errorMessage)
            }

            HStack {
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(store.text("选择保存位置…", "Export…")) { runExport() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasAnyScope)
            }
        }
        .padding(20)
        .frame(width: 490)
        .background(DQStyle.canvas)
    }

    private func backupToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.checkbox)
    }

    private var hasAnyScope: Bool {
        options.includeWorkspace || options.includeQuickNotes || options.includeInterviewLibrary || options.includePreferences
    }

    private func runExport() {
        let panel = NSSavePanel()
        if let utType = UTType(filenameExtension: UnifiedBackupArchive.fileExtension) {
            panel.allowedContentTypes = [utType]
        }
        panel.canCreateDirectories = true
        let suffix = options.excludeSensitive ? "-sanitized" : ""
        panel.nameFieldStringValue = "Way2Offer-backup-\(QuotaStore.dayKey(Date()))\(suffix).\(UnifiedBackupArchive.fileExtension)"
        panel.message = store.text("导出统一格式备份包（.w2obackup）", "Export unified Way2Offer backup (.w2obackup)")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let notesData = options.includeQuickNotes ? try noteStore.exportJSONData() : nil
            let prefs = options.includePreferences ? interview.exportBackupPreferences() : nil
            _ = try UnifiedBackupArchive.exportBundle(
                to: url,
                workspace: options.includeWorkspace ? store.data : nil,
                quickNotesData: notesData,
                interviewRoot: options.includeInterviewLibrary ? interview.root : nil,
                preferences: prefs,
                options: options
            )
            interview.notice = store.text("已导出统一备份：\(url.lastPathComponent)", "Exported backup: \(url.lastPathComponent)")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct UnifiedBackupImportSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @Environment(\.dismiss) private var dismiss

    let archiveURL: URL
    let inspection: UnifiedBackupInspection

    @State private var options = UnifiedBackupOptions.full
    @State private var errorMessage: String?
    @State private var result: UnifiedBackupImportResult?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("导入统一备份（.w2obackup）", "Import Unified Backup (.w2obackup)"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Text(store.text(
                "来源：\(archiveURL.lastPathComponent) · 导出时间：\(inspection.manifest.exportedAt)",
                "File: \(archiveURL.lastPathComponent) · Exported: \(inspection.manifest.exportedAt)"
            ))
            .font(.system(size: 11))
            .foregroundStyle(DQStyle.secondary)

            if let result {
                resultView(result)
            } else {
                selectionView
            }
        }
        .padding(20)
        .frame(width: 490)
        .background(DQStyle.canvas)
        .onAppear {
            options.includeWorkspace = inspection.containsWorkspace
            options.includeQuickNotes = inspection.containsQuickNotes
            options.includeInterviewLibrary = inspection.containsInterviewLibrary
            options.includePreferences = inspection.containsPreferences
        }
    }

    private func importToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.checkbox)
    }

    private var selectionView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                if inspection.containsWorkspace {
                    importToggle(store.text("学习工作区（将覆盖当前目标、任务与历史）", "Learning Workspace (replaces current goals, tasks & history)"), isOn: $options.includeWorkspace)
                }
                if inspection.containsQuickNotes {
                    importToggle(store.text("随手便签（将覆盖当前便签）", "Quick Notes (replaces current notes)"), isOn: $options.includeQuickNotes)
                }
                if inspection.containsInterviewLibrary {
                    importToggle(store.text("面试知识库与练习记录（保留当前内置模板规则）", "Interview Library & History (keeps current built-in templates)"), isOn: $options.includeInterviewLibrary)
                }
                if inspection.containsPreferences {
                    importToggle(store.text("界面外观与 AI 服务商配置（不含 API 密钥）", "Appearance & AI Profiles (no API keys)"), isOn: $options.includePreferences)
                }
            }
            .font(.system(size: 13))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dqCard(radius: 10)

            if let errorMessage {
                FieldError(message: errorMessage)
            }

            HStack {
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(store.text("确认导入并覆盖", "Confirm Import")) { runImport() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!(options.includeWorkspace || options.includeQuickNotes || options.includeInterviewLibrary || options.includePreferences))
            }
        }
    }

    private func resultView(_ summary: UnifiedBackupImportResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(store.text("导入完成", "Import Complete"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(DQStyle.success)
                .font(.system(size: 14, weight: .semibold))
            if summary.requiresAPIKeyReentry {
                Text(store.text("出于安全原因备份不含钥匙串密钥，请到「设置 → 模拟面试 → AI 模型」重新填写 API Key。", "API keys are never exported. Re-enter your API keys under Settings → Interview → AI Models."))
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            }
            if !summary.missingLocalPaths.isEmpty {
                Text(store.text("以下项目/经历的本机源码路径在当前电脑不存在，可稍后在项目卡片中重新定位：", "These local project/experience paths do not exist on this Mac and can be relocated later:"))
                    .font(.system(size: 12)).foregroundStyle(DQStyle.warning)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(summary.missingLocalPaths, id: \.self) { path in
                            Text("• \(path)").font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 110)
            }
            HStack {
                Spacer()
                Button(store.text("完成", "Done")) { dismiss() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func runImport() {
        do {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let rollbackURL = store.backupsFolderURL.appendingPathComponent("full-before-import-\(stamp).\(UnifiedBackupArchive.fileExtension)")
            let currentNotes = try? noteStore.exportJSONData()
            let currentPrefs = interview.exportBackupPreferences()
            _ = try? UnifiedBackupArchive.exportBundle(
                to: rollbackURL,
                workspace: store.data,
                quickNotesData: currentNotes,
                interviewRoot: interview.root,
                preferences: currentPrefs,
                options: .full
            )
            let summary = try UnifiedBackupArchive.importBundle(
                from: archiveURL,
                options: options,
                workspaceHandler: { try store.restoreWorkspaceData($0) },
                quickNotesHandler: { try noteStore.replaceAllNotes(from: $0) },
                interviewRoot: interview.root ?? InterviewLibrary.defaultURL,
                preferencesHandler: { try interview.applyBackupPreferences($0) },
                rollbackBackupURL: FileManager.default.fileExists(atPath: rollbackURL.path) ? rollbackURL : nil
            )
            if options.includeInterviewLibrary {
                try interview.reload()
            }
            result = summary
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
