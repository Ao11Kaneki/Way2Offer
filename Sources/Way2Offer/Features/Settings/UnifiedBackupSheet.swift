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
            Text(store.text("导出统一全量备份（.w2obackup）", "Export Full Backup (.w2obackup)"))
                .font(.system(size: 16, weight: .semibold))
            Text(store.text(
                "打包学习工作区、随手便签与面试知识库（含项目/经历文档、面经原文、练习记录与个人简历）；不打包内置规则模板与钥匙串 API 密钥。",
                "Bundles learning workspace, quick notes, and interview library (docs, raw interviews, sessions, resumes). Never exports Keychain API keys or built-in templates."
            ))
            .font(.system(size: 12))
            .foregroundStyle(DQStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                Toggle(store.text("学习工作区（目标、任务、打卡历史与备注）", "Learning Workspace (goals, tasks, history, notes)"), isOn: $options.includeWorkspace)
                Toggle(store.text("随手便签（quick-notes.json）", "Quick Notes (quick-notes.json)"), isOn: $options.includeQuickNotes)
                Toggle(store.text("个人面试知识库与全部练习/复盘痕迹", "Interview Knowledge Base & Practice History"), isOn: $options.includeInterviewLibrary)
                Toggle(store.text("界面外观与 AI 服务商配置（不含 API 密钥）", "Appearance & AI Provider Profiles (no API keys)"), isOn: $options.includePreferences)
                Divider()
                Toggle(store.text("脱敏导出（排除个人简历，隐藏严格脱敏经历的公司名与文档）", "Sanitized export (omit resumes & redact strict-confidentiality experiences)"), isOn: $options.excludeSensitive)
                    .disabled(!options.includeInterviewLibrary)
            }
            .font(.system(size: 13))
            .padding(12)
            .dqCard(radius: 10)

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.danger)
            }

            HStack {
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle())
                Button(store.text("选择保存位置…", "Export…")) { runExport() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(!hasAnyScope)
            }
        }
        .padding(20)
        .frame(width: 480)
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
            Text(store.text("导入统一备份（.w2obackup）", "Import Unified Backup (.w2obackup)"))
                .font(.system(size: 16, weight: .semibold))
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
        .frame(width: 480)
        .onAppear {
            options.includeWorkspace = inspection.containsWorkspace
            options.includeQuickNotes = inspection.containsQuickNotes
            options.includeInterviewLibrary = inspection.containsInterviewLibrary
            options.includePreferences = inspection.containsPreferences
        }
    }

    private var selectionView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if inspection.containsWorkspace {
                    Toggle(store.text("学习工作区（将覆盖当前目标、任务与历史）", "Learning Workspace (replaces current goals, tasks & history)"), isOn: $options.includeWorkspace)
                }
                if inspection.containsQuickNotes {
                    Toggle(store.text("随手便签（将覆盖当前便签）", "Quick Notes (replaces current notes)"), isOn: $options.includeQuickNotes)
                }
                if inspection.containsInterviewLibrary {
                    Toggle(store.text("面试知识库与练习记录（保留当前内置模板规则）", "Interview Library & History (keeps current built-in templates)"), isOn: $options.includeInterviewLibrary)
                }
                if inspection.containsPreferences {
                    Toggle(store.text("界面外观与 AI 服务商配置（不含 API 密钥）", "Appearance & AI Profiles (no API keys)"), isOn: $options.includePreferences)
                }
            }
            .font(.system(size: 13))
            .padding(12)
            .dqCard(radius: 10)

            Text(store.text(
                "导入前会自动在 Backups 目录保存当前状态的完整回滚快照。",
                "A full rollback snapshot of your current data will be saved automatically in Backups before replacing."
            ))
            .font(.system(size: 11))
            .foregroundStyle(DQStyle.secondary)

            if let errorMessage {
                Text(errorMessage).font(.system(size: 12)).foregroundStyle(DQStyle.danger)
            }

            HStack {
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }.buttonStyle(DQButtonStyle())
                Button(store.text("确认导入并覆盖", "Confirm Import")) { runImport() }
                    .buttonStyle(DQButtonStyle(prominent: true))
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
                Text(store.text("出于安全原因备份不含钥匙串密钥，请到「设置 → AI 配置」重新填写 API Key。", "API keys are never exported. Re-enter your API keys under Settings → AI Profiles."))
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            }
            if !summary.missingLocalPaths.isEmpty {
                Text(store.text("以下项目/经历的本机源码路径在当前电脑不存在，可稍后在项目卡片中重新定位：", "These local project/experience paths do not exist on this Mac and can be relocated later:"))
                    .font(.system(size: 12)).foregroundStyle(Color.orange)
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
                Button(store.text("完成", "Done")) { dismiss() }.buttonStyle(DQButtonStyle(prominent: true))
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
