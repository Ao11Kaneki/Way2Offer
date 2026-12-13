import SwiftUI
import AppKit

/// Daily reading lives in the existing review split view.
struct InterviewMemorizationReview: View {
    @ObservedObject var store: InterviewStore
    let list: InterviewMemorization
    var delete: () -> Void
    @State private var expanded = Set<String>()
    var body: some View {
        let questions = list.questions
        LazyVStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("当日背诵清单").font(.system(size: 22, weight: .medium))
                    Text("\(list.createdAt.isEmpty ? list.day : String(list.createdAt.prefix(16)).replacingOccurrences(of: "T", with: " ")) · \(questions.count) 题")
                        .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                Spacer()
                Button(action: delete) { Image(systemName: "trash") }
                    .buttonStyle(DQIconButtonStyle()).help("删除记录")
                    .disabled(store.syncing)
                Menu {
                    Button("导出背诵清单") {
                        store.perform {
                            try store.exportDailyMemorize(day: list.day)
                            store.notice = "背诵清单已导出到背诵清单目录。"
                        }
                    }
                } label: { Image(systemName: "square.and.arrow.up") }.fixedSize().help("导出本日资料")
                Button {
                    store.perform {
                        try store.exportDailyMemorize(day: list.day)
                        if let folder = store.outputFolder ?? store.localOutputFolder {
                            NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent("\(InterviewBankExport.listsDirectory)/\(store.memorizeDocName(for: list))")])
                        }
                    }
                } label: { Image(systemName: "folder") }.buttonStyle(DQIconButtonStyle()).help("查看清单文件")
            }
            ForEach(questions) { q in
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(q.displayID) · \(q.section) · \(q.topic)").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.accent)
                    Text(q.title).font(.system(size: 16, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    if q.isAlgorithm {
                        if !q.algorithmMetaLabel.isEmpty {
                            Text(q.algorithmMetaLabel)
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        }
                        InterviewAlgorithmNotesSection(question: q, store: nil)
                    } else if q.hasLegacySections {
                        Text("总结").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                        Text(InterviewDocuments.styledAnswer(q.memorizationAnswer.isEmpty ? "总结待补充，可展开详细。" : q.memorizationAnswer))
                            .font(.system(size: 14)).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                        DisclosureGroup("详细", isExpanded: Binding(get: { expanded.contains(q.id) }, set: {
                            if $0 { expanded.insert(q.id) } else { expanded.remove(q.id) }
                        })) {
                            if expanded.contains(q.id) {
                                Text(InterviewDocuments.styledAnswer(q.answer.isEmpty ? "详细待补充。" : q.answer))
                                    .font(.system(size: 14)).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                            }
                        }.font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    } else {
                        InterviewMarkdownView(text: q.answer.isEmpty ? "答案待补充。" : q.answer)
                        ForEach(Array(q.followups.enumerated()), id: \.offset) { n, f in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("追问 \(n + 1) · \(f.question)").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                                InterviewMarkdownView(text: f.answer.isEmpty ? "待补充" : f.answer)
                            }.padding(.top, 4)
                        }
                    }
                }.textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
