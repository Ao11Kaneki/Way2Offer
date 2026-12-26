import SwiftUI
import AppKit

/// Daily reading lives in the existing review split view.
struct InterviewMemorizationReview: View {
    @ObservedObject var store: InterviewStore
    let list: InterviewMemorization
    var delete: () -> Void
    @State private var expanded = Set<String>()
    @State private var expandedLinked = Set<String>()
    var body: some View {
        let questions = list.questions
        let jdMatches = list.jdMatches
        let bankLookup = Dictionary(store.questions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        LazyVStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                Text(list.displayTitle).font(.system(size: 22, weight: .medium))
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
            if list.isTargetedPaper {
                VStack(alignment: .leading, spacing: 10) {
                    if !list.jdSummary.isEmpty {
                        Text(list.jdSummary)
                            .font(.system(size: 13)).foregroundStyle(DQStyle.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !list.jdRequirements.isEmpty {
                        Text("考察维度：\(list.jdRequirements.joined(separator: " · "))")
                            .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !list.jdGaps.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11)).foregroundStyle(DQStyle.warning)
                                .padding(.top, 2)
                            Text("建议补充：\(list.jdGaps.joined(separator: "、"))")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .dqCard(radius: 10)
            }
            ForEach(questions) { q in
                let linkedQuestions = q.raw.strings("related_ids").compactMap { bankLookup[$0] }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(q.displayID) · \(q.section) · \(q.topic)").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.accent)
                    Text(q.title).font(.system(size: 16, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    if let match = jdMatches[q.id] {
                        let reqPart = match.requirement.isEmpty ? "" : "命中「\(match.requirement)」 · "
                        Text("契合 \(match.score) · \(reqPart)\(match.reason)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DQStyle.soft.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                    }
                    if !linkedQuestions.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    Text("联动原题").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                                    ForEach(linkedQuestions) { lq in
                                        let key = "\(q.id)|\(lq.id)"
                                        let isOpen = expandedLinked.contains(key)
                                        Button {
                                            if isOpen { expandedLinked.remove(key) } else { expandedLinked.insert(key) }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Text("\(lq.displayID) · \(String(lq.title.prefix(20)))")
                                                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 8.5))
                                            }
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(isOpen ? DQStyle.accent : DQStyle.ink)
                                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                                            .background(isOpen ? DQStyle.soft : DQStyle.surface, in: Capsule())
                                            .overlay(Capsule().strokeBorder(isOpen ? DQStyle.accent.opacity(0.45) : DQStyle.line, lineWidth: 0.75))
                                        }
                                        .buttonStyle(.plain)
                                        .help(lq.title)
                                    }
                                }
                                .dqHorizontalMouseScroll()
                            }
                            ForEach(linkedQuestions.filter { expandedLinked.contains("\(q.id)|\($0.id)") }) { lq in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("\(lq.displayID) · \(lq.section) · \(lq.topic)")
                                            .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                        Spacer()
                                        Button {
                                            expandedLinked.remove("\(q.id)|\(lq.id)")
                                        } label: { Image(systemName: "xmark").font(.system(size: 9.5)).foregroundStyle(DQStyle.secondary) }
                                        .buttonStyle(.plain)
                                    }
                                    Text(lq.title).font(.system(size: 13.5, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                                    InterviewMarkdownView(text: lq.answer.isEmpty ? "答案待补充。" : lq.answer)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(DQStyle.line))
                            }
                        }
                    }
                    if q.isAlgorithm {
                        if !q.algorithmMetaLabel.isEmpty {
                            Text(q.algorithmMetaLabel)
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        }
                        InterviewAlgorithmNotesSection(question: q, store: nil)
                    } else if q.hasOralAnswer && !q.hasLegacyBoundaries {
                        Text("口述速答").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.accent)
                        InterviewMarkdownView(text: q.memorizationAnswer)
                        if !q.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            DisclosureGroup("展开详细解析", isExpanded: Binding(get: { expanded.contains(q.id) }, set: {
                                if $0 { expanded.insert(q.id) } else { expanded.remove(q.id) }
                            })) {
                                if expanded.contains(q.id) {
                                    InterviewMarkdownView(text: q.answer)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                                }
                            }.font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        }
                        ForEach(Array(q.followups.enumerated()), id: \.offset) { n, f in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("追问 \(n + 1) · \(f.question)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                    if !f.frequencyLabel.isEmpty {
                                        Text(f.frequencyLabel)
                                            .font(.system(size: 10.5, weight: f.personalSeen > 0 ? .semibold : .medium))
                                            .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                            .padding(.horizontal, 7).padding(.vertical, 2)
                                            .background(f.personalSeen > 0 ? DQStyle.soft : DQStyle.track, in: Capsule())
                                    }
                                }
                                InterviewMarkdownView(text: f.answer.isEmpty ? "待补充" : f.answer)
                            }.padding(.top, 4)
                        }
                    } else if q.hasLegacyBoundaries {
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
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("追问 \(n + 1) · \(f.question)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                    if !f.frequencyLabel.isEmpty {
                                        Text(f.frequencyLabel)
                                            .font(.system(size: 10.5, weight: f.personalSeen > 0 ? .semibold : .medium))
                                            .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                            .padding(.horizontal, 7).padding(.vertical, 2)
                                            .background(f.personalSeen > 0 ? DQStyle.soft : DQStyle.track, in: Capsule())
                                    }
                                }
                                InterviewMarkdownView(text: f.answer.isEmpty ? "待补充" : f.answer)
                            }.padding(.top, 4)
                        }
                    }
                }.textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
