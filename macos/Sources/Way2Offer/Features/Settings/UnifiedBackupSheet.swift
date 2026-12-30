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
    @State private var diskExternalCount: Int = 0
    @State private var hasCoachConfig: Bool = true

    private var isZH: Bool { store.language == .chinese }

    private var liveCounts: [UnifiedBackupPart: Int] {
        let wsCount: Int = {
            if let goals = store.data.goals, !goals.isEmpty { return goals.count }
            if !store.data.tasks.isEmpty { return store.data.tasks.count }
            return store.data.history.count
        }()
        return [
            .workspace: wsCount,
            .quickNotes: noteStore.notes.count,
            .knowledgeBank: interview.questions.filter { $0.section == "八股" || $0.section == "业务" }.count,
            .algorithmBank: interview.questions.filter { $0.section == "算法" }.count,
            .projectBank: interview.questions.filter { $0.section == "项目" }.count,
            .projectDocs: interview.projectDocs.documents.count,
            .experienceBank: interview.questions.filter(\.isExperience).count,
            .experienceDocs: interview.experienceDocs.documents.count,
            .personalInterviews: interview.personalInterviews.count,
            .externalInterviews: max(interview.externalInterviews.count, diskExternalCount),
            .interviewSessions: interview.sessions.count,
            .freeSessions: interview.freeSessions.count,
            .memorizationLists: interview.memorizationLists.count,
            .interviewPlans: interview.plans.count,
            .resumes: interview.resumes.count,
            .jobDescriptions: interview.jobDescriptions.count,
            .jobBoard: (interview.jobBoard.records ?? []).count,
            .preferences: 1,
            .coachConfig: hasCoachConfig ? 1 : 0
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("导出统一备份（.w2obackup）", "Export Backup (.w2obackup)"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }

            UnifiedBackupPartSectionsView(
                availableParts: UnifiedBackupPart.allCases,
                counts: liveCounts,
                selectedParts: $options.parts,
                sanitizedResumes: options.excludeSensitive,
                isZH: isZH
            )

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $options.excludeSensitive) {
                    Text(store.text(
                        "脱敏导出（排除个人简历，隐藏严格脱敏经历的公司名与文档）",
                        "Sanitized export (omit resumes & redact strict-confidentiality experiences)"
                    ))
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.checkbox)
                .disabled(!options.isSensitiveOptionApplicable)
                .opacity(options.isSensitiveOptionApplicable ? 1 : 0.5)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dqCard(radius: 10)

            if let errorMessage {
                FieldError(message: errorMessage)
            }

            HStack {
                Text(options.isPartialExport
                     ? store.text("将导出部分备份（导入时仅替换所选模块）", "Partial backup (only selected modules replaced on import)")
                     : store.text("将导出完整备份（兼容旧版导入）", "Full backup (compatible with older versions)"))
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(store.text("选择保存位置…", "Export…")) { runExport() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(options.effectiveParts.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 600)
        .background(DQStyle.canvas)
        .onAppear {
            if let root = interview.root {
                let diskCounts = UnifiedBackupArchive.computeInterviewCounts(in: root)
                diskExternalCount = diskCounts[.externalInterviews] ?? 0
                hasCoachConfig = (diskCounts[.coachConfig] ?? 0) > 0
            }
        }
    }

    private func runExport() {
        let panel = NSSavePanel()
        if let utType = UTType(filenameExtension: UnifiedBackupArchive.fileExtension) {
            panel.allowedContentTypes = [utType]
        }
        panel.canCreateDirectories = true
        let partialSuffix = options.isPartialExport ? "-partial" : ""
        let sanitizedSuffix = (options.excludeSensitive && options.isSensitiveOptionApplicable) ? "-sanitized" : ""
        panel.nameFieldStringValue = "Way2Offer-backup-\(QuotaStore.dayKey(Date()))\(partialSuffix)\(sanitizedSuffix).\(UnifiedBackupArchive.fileExtension)"
        panel.message = store.text("导出统一格式备份包（.w2obackup）", "Export unified Way2Offer backup (.w2obackup)")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let effective = options.effectiveParts
            let notesData = effective.contains(.quickNotes) ? try noteStore.exportJSONData() : nil
            let prefs = effective.contains(.preferences) ? interview.exportBackupPreferences() : nil
            var exportOpts = options
            if !exportOpts.isSensitiveOptionApplicable { exportOpts.excludeSensitive = false }
            let manifest = try UnifiedBackupArchive.exportBundle(
                to: url,
                workspace: effective.contains(.workspace) ? store.data : nil,
                quickNotesData: notesData,
                interviewRoot: !exportOpts.selectedInterviewParts.isEmpty ? interview.root : nil,
                preferences: prefs,
                options: exportOpts
            )
            let count = manifest.includedParts?.count ?? effective.count
            interview.notice = exportOpts.isPartialExport
                ? store.text("已导出部分备份（\(count) 项）：\(url.lastPathComponent)", "Exported partial backup (\(count) parts): \(url.lastPathComponent)")
                : store.text("已导出统一备份：\(url.lastPathComponent)", "Exported backup: \(url.lastPathComponent)")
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

    private var isZH: Bool { store.language == .chinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("导入统一备份（.w2obackup）", "Import Unified Backup (.w2obackup)"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Text(store.text(
                "来源：\(archiveURL.lastPathComponent) · 导出时间：\(inspection.manifest.exportedAt)\(inspection.manifest.sanitizedExport ? " · 已脱敏" : "")",
                "File: \(archiveURL.lastPathComponent) · Exported: \(inspection.manifest.exportedAt)\(inspection.manifest.sanitizedExport ? " · Sanitized" : "")"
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
        .frame(width: 600)
        .background(DQStyle.canvas)
        .onAppear {
            options = UnifiedBackupOptions(parts: Set(inspection.availableParts))
        }
    }

    private var selectionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.text(
                "仅替换下方勾选的模块，未包含或未勾选的模块将保持原样；导入前会自动生成完整回滚快照。",
                "Only checked modules will be replaced; unselected or absent modules stay intact. A full rollback snapshot is saved automatically."
            ))
            .font(.system(size: 11.5))
            .foregroundStyle(DQStyle.secondary)

            UnifiedBackupPartSectionsView(
                availableParts: inspection.availableParts,
                counts: inspection.partCounts,
                selectedParts: $options.parts,
                sanitizedResumes: false,
                isZH: isZH
            )

            if let errorMessage {
                FieldError(message: errorMessage)
            }

            HStack {
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(store.text("确认导入并覆盖所选", "Import Selected")) { runImport() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(options.parts.intersection(Set(inspection.availableParts)).isEmpty)
            }
        }
    }

    private func resultView(_ summary: UnifiedBackupImportResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(store.text("导入完成", "Import Complete"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(DQStyle.success)
                .font(.system(size: 14, weight: .semibold))
            if !summary.restoredParts.isEmpty {
                let names = summary.restoredParts.map { $0.title(zh: isZH) }.joined(separator: "、")
                Text(store.text("已恢复模块（\(summary.restoredParts.count) 项）：\(names)", "Restored (\(summary.restoredParts.count)): \(names)"))
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
            if !options.selectedInterviewParts.isEmpty {
                try interview.reload()
            }
            result = summary
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct UnifiedBackupPartSectionsView: View {
    let availableParts: [UnifiedBackupPart]
    let counts: [UnifiedBackupPart: Int]
    @Binding var selectedParts: Set<UnifiedBackupPart>
    let sanitizedResumes: Bool
    let isZH: Bool

    private var availableSet: Set<UnifiedBackupPart> { Set(availableParts) }

    private var visibleGroups: [(group: UnifiedBackupGroup, parts: [UnifiedBackupPart])] {
        UnifiedBackupGroup.allCases.compactMap { group in
            let parts = group.parts.filter { availableSet.contains($0) }
            return parts.isEmpty ? nil : (group, parts)
        }
    }

    private var selectedCount: Int {
        selectedParts.intersection(availableSet).count
    }

    private var nonEmptyParts: Set<UnifiedBackupPart> {
        Set(availableParts.filter { (counts[$0] ?? 0) > 0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(isZH ? "已选 \(selectedCount) / \(availableParts.count) 项" : "Selected \(selectedCount) / \(availableParts.count)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                Spacer()
                Button(isZH ? "全选" : "Select All") {
                    selectedParts = availableSet
                }
                .font(.system(size: 11.5)).buttonStyle(.plain).foregroundStyle(DQStyle.accent)
                Button(isZH ? "仅选已有内容" : "Non-empty Only") {
                    selectedParts = nonEmptyParts
                }
                .font(.system(size: 11.5)).buttonStyle(.plain).foregroundStyle(DQStyle.accent)
                .disabled(nonEmptyParts.isEmpty)
                Button(isZH ? "清空" : "Clear") {
                    selectedParts.removeAll()
                }
                .font(.system(size: 11.5)).buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                .disabled(selectedCount == 0)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(visibleGroups, id: \.group) { entry in
                        groupCard(group: entry.group, parts: entry.parts)
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(maxHeight: 370)
        }
    }

    private func groupCard(group: UnifiedBackupGroup, parts: [UnifiedBackupPart]) -> some View {
        let groupSet = Set(parts)
        let selectedInGroup = selectedParts.intersection(groupSet).count
        let allInGroup = selectedInGroup == parts.count
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: parts.count == 2 ? 2 : 3)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(group.title(zh: isZH))
                    .font(.system(size: 12, weight: .semibold))
                Text("\(selectedInGroup)/\(parts.count)")
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Button(allInGroup ? (isZH ? "取消本组" : "Deselect") : (isZH ? "全选本组" : "Select Group")) {
                    if allInGroup {
                        selectedParts.subtract(groupSet)
                    } else {
                        selectedParts.formUnion(groupSet)
                    }
                }
                .font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(DQStyle.accent)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 7) {
                ForEach(parts) { part in
                    let omittedBySanitize = sanitizedResumes && part == .resumes
                    let count = counts[part] ?? 0
                    let badge = countBadge(for: part, count: count, omittedBySanitize: omittedBySanitize)
                    Toggle(isOn: Binding(
                        get: { selectedParts.contains(part) },
                        set: { enabled in
                            if enabled { selectedParts.insert(part) } else { selectedParts.remove(part) }
                        }
                    )) {
                        HStack(spacing: 4) {
                            Text(part.title(zh: isZH))
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Text(badge.text)
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                                .foregroundStyle(badge.dimmed ? DQStyle.secondary.opacity(0.6) : DQStyle.secondary)
                                .lineLimit(1)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .opacity(omittedBySanitize ? 0.55 : 1)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 10)
    }

    private func countBadge(for part: UnifiedBackupPart, count: Int, omittedBySanitize: Bool) -> (text: String, dimmed: Bool) {
        if omittedBySanitize {
            return (isZH ? "脱敏跳过" : "Omitted", true)
        }
        if part.isConfigPart {
            return count > 0 ? (isZH ? "已配置" : "Set", false) : (isZH ? "暂无" : "—", true)
        }
        if count == 0 {
            return (isZH ? "暂无" : "—", true)
        }
        return ("\(count)", false)
    }
}
