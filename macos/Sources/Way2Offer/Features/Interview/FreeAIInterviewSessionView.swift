import AppKit
import SwiftUI

struct FreeAIInterviewSessionView: View {
    @ObservedObject var store: InterviewStore
    let session: FreeAIInterviewSession
    var openHistory: () -> Void
    var startNextRound: ((FreeAIInterviewSession) -> Void)? = nil
    @State private var draft = ""
    @State private var copied = false
    @State private var showJDPopover = false
    @State private var confirmEarlyFinish = false
    @State private var confirmFinishDirect = false
    @State private var confirmDiscard = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 14) {
            headerBar
            conversationArea
            if let err = store.freeStreamError {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                    Text(err).font(.system(size: 12)).foregroundStyle(DQStyle.secondary).lineLimit(3)
                    Spacer()
                    Button("重试") { store.retryFreeInterviewReply() }.buttonStyle(DQButtonStyle())
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.35)))
            }
            if session.active {
                inputBar
            } else {
                completedBar
            }
        }
        .onAppear {
            draft = store.draft(session: session.id, event: "free")
        }
        .onChange(of: draft) { _, value in
            if session.active {
                store.saveDraft(value, session: session.id, event: "free")
            }
        }
        .confirmationDialog("提前结束并生成复盘？", isPresented: $confirmEarlyFinish, titleVisibility: .visible) {
            Button("结束并让 AI 生成复盘") {
                store.sendFreeInterviewMessage("提前结束", markFinishedAfterReply: true)
            }
        } message: { Text("面试官将立即停止提问并输出综合评估、逐题复盘与结构化回执。") }
        .confirmationDialog("不等待 AI 总结，直接结束并保存？", isPresented: $confirmFinishDirect, titleVisibility: .visible) {
            Button("直接结束并归档") {
                store.finishFreeInterview(session.id)
                openHistory()
            }
        } message: { Text("将保留已发生的全部对话并归档到历史复盘。") }
        .confirmationDialog("放弃并删除这场自由面试？", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("删除本场面试", role: .destructive) {
                store.perform { try store.deleteFreeSession(session) }
            }
        } message: { Text("将直接退出并移除本场本地记录，此操作不可撤销。") }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Circle().fill(session.active ? DQStyle.success : DQStyle.secondary).frame(width: 6, height: 6)
            Text("自由 AI 面试").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DQStyle.accent)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(DQStyle.soft, in: Capsule())
            Text(session.displayTitle).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            if let jd = session.jobDescription, session.hasJobDescription {
                Button {
                    showJDPopover.toggle()
                } label: {
                    Label("JD", systemImage: "doc.text")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                }
                .buttonStyle(.plain)
                .help("查看本场岗位 JD")
                .popover(isPresented: $showJDPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本场岗位 JD · \(session.displayTitle)")
                            .font(.system(size: 13, weight: .semibold))
                        ScrollView {
                            Text(jd)
                                .font(.system(size: 12)).lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .frame(width: 420, height: 320)
                }
            }
            Text("\(session.providerName) · \(session.modelName)")
                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
            if let tag = session.latestProgressTag {
                Text(tag)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.ink)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(DQStyle.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(DQStyle.line))
            }
            Spacer()
            if session.active {
                Button("暂存退出") {
                    store.cancelFreeInterviewStream()
                    store.activeFreeSessionID = nil
                }
                .buttonStyle(DQButtonStyle())
                .help("保留当前进度与输入草稿，稍后可继续")
                Button("提前结束并复盘") {
                    confirmEarlyFinish = true
                }
                .buttonStyle(DQButtonStyle())
                .disabled(store.freeStreaming)
                Menu {
                    Button("直接结束并保存（不等待 AI 复盘）…") { confirmFinishDirect = true }
                    Divider()
                    Button("放弃并删除本场…", role: .destructive) { confirmDiscard = true }
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("本场更多操作")
            }
        }
    }

    private var conversationArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(session.messages) { turn in
                        turnBubble(turn)
                    }
                    if store.freeStreaming {
                        streamingBubble
                    }
                    Color.clear.frame(height: 1).id("free-chat-bottom")
                }
                .padding(.vertical, 10).padding(.horizontal, 2)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: session.messages.count) { _, _ in
                proxy.scrollTo("free-chat-bottom", anchor: .bottom)
            }
            .onChange(of: store.freeStreamingText.count) { _, _ in
                proxy.scrollTo("free-chat-bottom", anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension FreeAIInterviewSessionView {
    @ViewBuilder
    func turnBubble(_ turn: FreeAIInterviewTurn) -> some View {
        if turn.isAssistant {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13))
                    .foregroundStyle(DQStyle.accent)
                    .frame(width: 28, height: 28)
                    .background(DQStyle.accent.opacity(0.10), in: Circle())
                InterviewMarkdownView(text: FreeAIInterviewReceiptParser.stripReceiptBlock(from: turn.content))
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DQStyle.line))
                Spacer(minLength: 28)
            }
        } else {
            HStack {
                Spacer(minLength: 64)
                Text(turn.content)
                    .font(.system(size: 14)).lineSpacing(5)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .background(DQStyle.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    var streamingBubble: some View {
        let stripped = FreeAIInterviewReceiptParser.stripStreamingReceipt(from: store.freeStreamingText)
        return HStack(alignment: .top, spacing: 10) {
            ProgressView().controlSize(.small)
                .frame(width: 28, height: 28)
                .background(DQStyle.accent.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 8) {
                if store.freeStreamingText.isEmpty {
                    Text("面试官正在思考…").font(.system(size: 13)).foregroundStyle(DQStyle.secondary)
                } else {
                    if !stripped.text.isEmpty {
                        Text(stripped.text)
                            .font(.system(size: 14)).lineSpacing(5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if stripped.generatingReceipt {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("正在整理结构化复盘回执…")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DQStyle.accent)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(DQStyle.soft.opacity(0.75), in: Capsule())
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DQStyle.accent.opacity(0.3)))
            Spacer(minLength: 28)
        }
    }

    var inputBar: some View {
        VStack(spacing: 8) {
            TextEditor(text: $draft)
                .font(.system(size: 14)).lineSpacing(4)
                .scrollContentBackground(.hidden)
                .focused($inputFocused)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty && !inputFocused {
                        Text("输入你的回答…")
                            .font(.system(size: 14)).foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false)
                    }
                }
                .frame(height: 88)
            HStack(spacing: 8) {
                Button("跳过") { store.sendFreeInterviewMessage("跳过") }
                    .buttonStyle(DQButtonStyle()).disabled(store.freeStreaming)
                Button("给点提示") { store.sendFreeInterviewMessage("提示") }
                    .buttonStyle(DQButtonStyle()).disabled(store.freeStreaming)
                Spacer()
                if store.freeStreaming {
                    Button("停止生成") { store.cancelFreeInterviewStream() }
                        .buttonStyle(DQButtonStyle())
                } else {
                    let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        let text = draft
                        draft = ""
                        store.clearDraft(session: session.id, event: "free")
                        store.sendFreeInterviewMessage(text)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 30, height: 30).background(DQStyle.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(empty)
                    .opacity(empty ? 0.4 : 1)
                }
            }
        }
        .padding(12)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DQStyle.line))
    }

    var completedBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(DQStyle.success)
            Text("本场自由 AI 面试已结束")
                .font(.system(size: 12.5)).foregroundStyle(DQStyle.secondary)
            Spacer()
            Button(copied ? "已复制记录" : "复制复盘记录") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(session.transcriptMarkdown, forType: .string)
            }.buttonStyle(DQButtonStyle())
            Button("查看历史复盘") {
                store.pendingHistoryItemID = "free:" + session.id
                store.activeFreeSessionID = nil
                openHistory()
            }.buttonStyle(DQButtonStyle())
            if let startNextRound {
                Button {
                    startNextRound(session)
                } label: {
                    Label(ExternalInterviewRound.nextRoundButtonTitle(after: session.roundTitle), systemImage: "arrow.right.circle")
                }.buttonStyle(DQButtonStyle(prominent: true))
            }
            Button("返回首页") {
                store.activeFreeSessionID = nil
            }.buttonStyle(DQButtonStyle(prominent: startNextRound == nil))
        }
        .padding(12)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DQStyle.line))
    }
}
