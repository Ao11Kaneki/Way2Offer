import SwiftUI

struct SyncConflictSectionView: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var sync: SyncCoordinator
    let conflicts: [SyncConflictDTO]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.text("待解决冲突（\(conflicts.count)）", "Unresolved Conflicts (\(conflicts.count))"))
                .font(.system(size: 11, weight: .semibold))
            ForEach(conflicts) { conflict in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(conflictTitle(conflict.conflictID))
                            .font(.system(size: 11, weight: .medium))
                        Spacer(minLength: 4)
                        Text(conflict.uid)
                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                    }
                    if let baseText = summarizeJSON(conflict.base), !baseText.isEmpty {
                        Text(store.text("共同基线：\(baseText)", "Base: \(baseText)"))
                            .font(.system(size: 10)).foregroundStyle(DQStyle.secondary).lineLimit(2)
                    }
                    if conflict.conflictID.hasPrefix("delete:") {
                        HStack(spacing: 8) {
                            Button(store.text("恢复编辑副本", "Restore Edited Copy")) {
                                Task { try? await sync.resolveConflict(conflictID: conflict.conflictID, expectedVariantsDigest: conflict.variantsDigest, restore: true) }
                            }.buttonStyle(DQButtonStyle(prominent: true)).disabled(sync.busy)
                            Button(store.text("保留删除", "Keep Deleted")) {
                                Task { try? await sync.resolveConflict(conflictID: conflict.conflictID, expectedVariantsDigest: conflict.variantsDigest, keepDeleted: true) }
                            }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                        }
                    } else {
                        ForEach(parseVariants(conflict.variants), id: \.key) { item in
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.key).font(.system(size: 10, design: .monospaced)).foregroundStyle(DQStyle.secondary)
                                    Text(item.summary).font(.system(size: 11)).lineLimit(3)
                                }
                                Spacer(minLength: 4)
                                Button(store.text("采用此版", "Use This")) {
                                    Task { try? await sync.resolveConflict(conflictID: conflict.conflictID, expectedVariantsDigest: conflict.variantsDigest, variantKey: item.key) }
                                }.buttonStyle(DQButtonStyle()).disabled(sync.busy)
                            }
                        }
                    }
                }
                .padding(8)
                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func conflictFieldSuffix(_ cid: String) -> String {
        guard cid.hasPrefix("record:"), let idx = cid.lastIndex(of: ":") else { return "" }
        let field = String(cid[cid.index(after: idx)...])
        return field.isEmpty ? "" : "（\(field)）"
    }

    private func conflictTitle(_ cid: String) -> String {
        if cid.hasPrefix("progress:") { return store.text("任务进度冲突", "Task Progress Conflict") }
        if cid.hasPrefix("delete:") { return store.text("删除与编辑并发冲突", "Delete vs Edit Conflict") }
        let suffix = conflictFieldSuffix(cid)
        if cid.contains(":interview_session:") || cid.contains(":free_session:") { return store.text("面试会话分支冲突", "Interview Branch Conflict") + suffix }
        if cid.contains(":library_file:") { return store.text("资料库文档/附件冲突", "Library File Conflict") + suffix }
        if cid.contains(":quick_note:") { return store.text("便签正文冲突", "Quick Note Conflict") + suffix }
        if cid.contains(":job_board:") || cid.contains(":job_application:") { return store.text("投递进度冲突", "Job Board Conflict") + suffix }
        if cid.contains(":bank_") { return store.text("题库条目冲突", "Question Bank Conflict") + suffix }
        return store.text("记录字段冲突", "Record Field Conflict") + suffix
    }

    private func summarizeJSON(_ raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any], !dict.isEmpty else { return nil }
        let s = String(data: data, encoding: .utf8) ?? ""
        return s.count > 120 ? "\(s.prefix(120))…" : s
    }

    private func parseVariants(_ raw: String) -> [(key: String, summary: String)] {
        guard let data = raw.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return dict.keys.sorted().map { key in
            let val = dict[key]
            let s: String
            if let str = val as? String {
                s = str.count > 120 ? "\(str.prefix(120))…" : str
            } else if let v = val, let d = try? JSONSerialization.data(withJSONObject: v), let js = String(data: d, encoding: .utf8) {
                s = js.count > 120 ? "\(js.prefix(120))…" : js
            } else {
                s = String(describing: val ?? "")
            }
            return (key: key, summary: s)
        }
    }
}
