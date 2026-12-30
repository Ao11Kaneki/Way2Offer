import SwiftUI
import AppKit

struct ExternalInterviewListColumn: View {
    let interviews: [ExternalInterview]
    let questionsByID: [String: InterviewQuestion]
    @Binding var selectedID: String?
    @Binding var search: String
    var onOpenInNewTab: ((String) -> Void)? = nil
    var onAdjustPracticeCount: ((String, Int) -> Void)? = nil
    var onCollapse: (() -> Void)? = nil

    @State private var companyFilter = ""
    @State private var roundFilter = ""

    private var companies: [(name: String, count: Int)] {
        ExternalInterviewLoader.companySummary(from: interviews)
    }

    private var filtered: [ExternalInterview] {
        interviews.filter { item in
            if !companyFilter.isEmpty && item.company != companyFilter { return false }
            if !roundFilter.isEmpty {
                switch roundFilter {
                case "一面": if !item.round.contains("一面") { return false }
                case "二面": if !item.round.contains("二面") { return false }
                case "三面": if !item.round.contains("三面") { return false }
                case "其他":
                    if item.round.contains("一面") || item.round.contains("二面") || item.round.contains("三面") { return false }
                default: break
                }
            }
            guard !search.isEmpty else { return true }
            if item.displayTitle.localizedCaseInsensitiveContains(search)
                || item.name.localizedCaseInsensitiveContains(search)
                || item.company.localizedCaseInsensitiveContains(search)
                || item.role.localizedCaseInsensitiveContains(search)
                || item.round.localizedCaseInsensitiveContains(search)
                || item.searchText.localizedCaseInsensitiveContains(search) {
                return true
            }
            return item.linkedQuestionIDs.contains { qid in
                qid.localizedCaseInsensitiveContains(search)
                    || (questionsByID[qid]?.title.localizedCaseInsensitiveContains(search) == true)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            filterBar
            Divider().overlay(DQStyle.line)

            if filtered.isEmpty {
                InterviewEmptyState(
                    icon: "doc.text.magnifyingglass",
                    title: interviews.isEmpty ? "还没有外部面经" : "没有匹配的场次",
                    detail: interviews.isEmpty
                        ? "通过「导入面经」导入真实面经后，可在此完整阅读自测或一键开考。"
                        : "调整公司/轮次筛选条件或搜索词试试。"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filtered) { item in
                            row(item)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text("外部面经").font(.system(size: 13, weight: .semibold))
            Text("\(filtered.count) 场")
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
                .monospacedDigit()
            Spacer()
            Button {
                if let picked = filtered.randomElement() {
                    selectedID = picked.id
                }
            } label: {
                Label("随机抽场", systemImage: "shuffle")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(DQButtonStyle())
            .disabled(filtered.isEmpty)
            .help("从当前筛选结果中随机抽取一场真实面经")
            if let onCollapse {
                Button(action: onCollapse) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(DQIconButtonStyle())
                .help("收起面经列表")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            Menu {
                Button {
                    companyFilter = ""
                } label: {
                    if companyFilter.isEmpty {
                        Label("全部公司（\(interviews.count)）", systemImage: "checkmark")
                    } else {
                        Text("全部公司（\(interviews.count)）")
                    }
                }
                if !companies.isEmpty {
                    Divider()
                    ForEach(companies.prefix(40), id: \.name) { comp in
                        Button {
                            companyFilter = comp.name
                        } label: {
                            let label = "\(comp.name)（\(comp.count) 场）"
                            if companyFilter == comp.name {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "building.2").font(.system(size: 10.5))
                    Text(companyFilter.isEmpty ? "选择公司" : companyFilter)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(!companyFilter.isEmpty ? DQStyle.accent : DQStyle.ink)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(!companyFilter.isEmpty ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(!companyFilter.isEmpty ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("按公司筛选外部面经")

            Menu {
                Button {
                    roundFilter = ""
                } label: {
                    if roundFilter.isEmpty {
                        Label("全部轮次", systemImage: "checkmark")
                    } else {
                        Text("全部轮次")
                    }
                }
                Divider()
                ForEach(["一面", "二面", "三面", "其他"], id: \.self) { r in
                    Button {
                        roundFilter = r
                    } label: {
                        if roundFilter == r {
                            Label(r, systemImage: "checkmark")
                        } else {
                            Text(r)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(roundFilter.isEmpty ? "全部轮次" : roundFilter)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(!roundFilter.isEmpty ? DQStyle.accent : DQStyle.ink)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(!roundFilter.isEmpty ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(!roundFilter.isEmpty ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("按面试轮次筛选")

            Spacer(minLength: 0)
            if !companyFilter.isEmpty || !roundFilter.isEmpty {
                Button("重置") {
                    companyFilter = ""
                    roundFilter = ""
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private func row(_ item: ExternalInterview) -> some View {
        let active = selectedID == item.id
        let activeLinkedCount = item.linkedQuestionIDs.filter { questionsByID[$0] != nil }.count
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.displayTitle)
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? DQStyle.accent : DQStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("已练 \(item.practiceCount) 次")
                    .font(.system(size: 11, weight: item.practiceCount > 0 ? .medium : .regular))
                    .foregroundStyle(item.practiceCount > 0 ? DQStyle.accent : DQStyle.secondary.opacity(0.75))
                    .monospacedDigit()
                    .fixedSize()
            }
            HStack(spacing: 6) {
                Text(item.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(activeLinkedCount > 0 ? "\(activeLinkedCount) 题关联" : "原文")
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(active ? DQStyle.soft : DQStyle.surface.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? DQStyle.accent.opacity(0.28) : DQStyle.line.opacity(0.6)))
        .contentShape(Rectangle())
        .onTapGesture {
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount >= 2, let onOpenInNewTab {
                onOpenInNewTab(item.id)
            } else {
                selectedID = item.id
            }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onOpenInNewTab?(item.id)
            }
        )
        .accessibilityAddTraits(.isButton)
        .help("单击切换 · 双击在新标签页打开")
        .contextMenu {
            if let onAdjustPracticeCount {
                Button("练习次数 +1") { onAdjustPracticeCount(item.id, 1) }
                if item.practiceCount > 0 {
                    Button("练习次数 -1") { onAdjustPracticeCount(item.id, -1) }
                }
                Divider()
            }
            if let onOpenInNewTab {
                Button("在新标签页打开") { onOpenInNewTab(item.id) }
            }
        }
    }
}

struct ExternalInterviewDetailColumn: View {
    @ObservedObject var store: InterviewStore
    let interview: ExternalInterview?
    let questionsByID: [String: InterviewQuestion]
    @Binding var focusDetail: Bool
    var showFocusToggle: Bool = true
    var onJumpToQuestion: (String) -> Void
    var onStartExam: (ExternalInterview) -> Void

    @State private var expandedQuestionIDs = Set<String>()
    @State private var expandedFollowupQuestionIDs = Set<String>()
    @State private var rawTextCache = ""
    @State private var copiedRaw = false

    var body: some View {
        if let item = interview {
            let linkedQuestions = item.linkedQuestionIDs.compactMap { questionsByID[$0] }.filter { !$0.isDeprecated }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(item, linkedCount: linkedQuestions.count)
                    rawTextSection(item)
                    if !linkedQuestions.isEmpty {
                        linkedReferenceSection(linkedQuestions)
                    }
                }
                .padding(22)
            }
            .id(item.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DQStyle.canvas)
            .onChange(of: item.id, initial: true) { _, _ in
                expandedQuestionIDs.removeAll()
                expandedFollowupQuestionIDs.removeAll()
                copiedRaw = false
                if let root = store.root {
                    rawTextCache = ExternalInterviewLoader.loadRawText(for: item, libraryRoot: root)
                } else {
                    rawTextCache = ""
                }
            }
        } else {
            InterviewEmptyState(
                icon: "doc.text.magnifyingglass",
                title: "选择一场外部面经",
                detail: "完整阅读真实面经原文并在下方按需展开关联题库参考，或一键用这场面经开考。"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DQStyle.canvas)
        }
    }

    private func header(_ item: ExternalInterview, linkedCount: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.displayTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)

                DQFlowLayout(spacing: 6, lineSpacing: 6) {
                    if !item.company.isEmpty && item.company != "未知" {
                        metaChip(icon: "building.2", text: item.company)
                    }
                    if !item.normalizedDate.isEmpty {
                        metaChip(icon: "calendar", text: item.normalizedDate)
                    }
                    if !item.round.isEmpty {
                        metaChip(icon: "flag", text: item.round)
                    }
                    if linkedCount > 0 {
                        metaChip(icon: "books.vertical", text: "关联 \(linkedCount) 道题库题")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .top, spacing: 8) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(rawTextCache, forType: .string)
                    copiedRaw = true
                } label: {
                    Label(copiedRaw ? "已复制原文" : "复制原文", systemImage: copiedRaw ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(DQButtonStyle())
                .disabled(rawTextCache.isEmpty)

                VStack(spacing: 6) {
                    Button {
                        onStartExam(item)
                    } label: {
                        Label("用这场面经开考", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DQButtonStyle())
                    .help("把这场完整真实面经载入自由 AI / 外部 AI 模拟面试")

                    practiceCountButton(item)
                }
                .fixedSize(horizontal: true, vertical: false)

                if showFocusToggle {
                    Button {
                        focusDetail.toggle()
                    } label: {
                        Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help(focusDetail ? "还原三栏视图" : "宽屏专注查看")
                }
            }
        }
    }

    private func rawTextSection(_ item: ExternalInterview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if rawTextCache.isEmpty {
                InterviewEmptyState(
                    icon: "doc.text",
                    title: "暂无原文内容",
                    detail: item.rawFile.isEmpty ? "该场记录未关联原文文件。" : "未找到文件：\(item.rawFile)"
                )
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                InterviewMarkdownView(text: rawTextCache, libraryRoot: store.root)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dqCard(radius: 10)
            }
        }
    }

    private func linkedReferenceSection(_ linkedQuestions: [InterviewQuestion]) -> some View {
        let allIDs = Set(linkedQuestions.map(\.id))
        let allExpanded = !allIDs.isEmpty && allIDs.isSubset(of: expandedQuestionIDs)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("本场关联题库参考")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("\(linkedQuestions.count) 题")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
                Spacer()
                Button(allExpanded ? "全部收起答案" : "全部展开答案") {
                    expandedQuestionIDs = allExpanded ? [] : allIDs
                }
                .buttonStyle(DQButtonStyle())
                .font(.system(size: 11.5))
            }

            ForEach(Array(linkedQuestions.enumerated()), id: \.element.id) { offset, q in
                linkedQuestionCard(q, index: offset + 1)
            }
        }
    }

    private func linkedQuestionCard(_ q: InterviewQuestion, index: Int) -> some View {
        let expanded = expandedQuestionIDs.contains(q.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    if expanded { expandedQuestionIDs.remove(q.id) } else { expandedQuestionIDs.insert(q.id) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .frame(width: 12)
                        Text("\(index).")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .monospacedDigit()
                        Text(q.displayID)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(DQStyle.soft, in: Capsule())
                        Text(q.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DQStyle.ink)
                            .lineLimit(expanded ? nil : 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    onJumpToQuestion(q.id)
                } label: {
                    Label("题卡", systemImage: "arrow.up.right")
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                }
                .buttonStyle(.plain)
                .help("在新标签页打开完整题卡")
            }

            if expanded {
                Divider().overlay(DQStyle.line)
                if !q.memorizationAnswer.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("口述速答")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                        InterviewMarkdownView(text: q.memorizationAnswer, libraryRoot: store.root)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                }
                if !q.answer.isEmpty {
                    InterviewMarkdownView(text: q.answer, libraryRoot: store.root)
                }
                if !q.followups.isEmpty {
                    let showAll = expandedFollowupQuestionIDs.contains(q.id)
                    let visibleFollowups = showAll ? q.followups : Array(q.followups.prefix(4))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text("常见追问（\(q.followups.count)）")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                            if q.followups.count > 4 {
                                Button(showAll ? "收起" : "展开全部 \(q.followups.count) 条") {
                                    if showAll { expandedFollowupQuestionIDs.remove(q.id) }
                                    else { expandedFollowupQuestionIDs.insert(q.id) }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DQStyle.accent)
                            }
                        }
                        ForEach(Array(visibleFollowups.enumerated()), id: \.offset) { _, fu in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("• \(fu.question)").font(.system(size: 12, weight: .medium))
                                if !fu.answer.isEmpty {
                                    InterviewMarkdownView(text: fu.answer, libraryRoot: store.root)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 10)
    }

    @ViewBuilder
    private func practiceCountButton(_ item: ExternalInterview) -> some View {
        let count = item.practiceCount
        if count == 0 {
            Button {
                store.perform { _ = try store.adjustExternalInterviewPracticeCount(id: item.id, delta: 1) }
            } label: {
                HStack(spacing: 6) {
                    Text("已练 0 次").monospacedDigit()
                    Image(systemName: "plus").font(.system(size: 10.5, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(DQButtonStyle())
            .help("累计练习次数（用这场面经开考会自动 +1，点击手动 +1）")
        } else {
            HStack(spacing: 0) {
                Button {
                    store.perform { _ = try store.adjustExternalInterviewPracticeCount(id: item.id, delta: -1) }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DQStyle.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("练习次数 -1")

                Button {
                    store.perform { _ = try store.adjustExternalInterviewPracticeCount(id: item.id, delta: 1) }
                } label: {
                    HStack(spacing: 5) {
                        Text("已练 \(count) 次")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DQStyle.accent)
                            .monospacedDigit()
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.trailing, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("练习次数 +1")
            }
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(DQStyle.surface)
                    .shadow(color: DQStyle.shadow, radius: 2, y: 1)
            }
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line, lineWidth: 1))
            .help("累计练习次数（用这场面经开考会自动 +1，也可手动增减）")
        }
    }

    private func metaChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text).font(.system(size: 11)).lineLimit(1)
        }
        .foregroundStyle(DQStyle.secondary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(DQStyle.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(DQStyle.line))
    }
}
