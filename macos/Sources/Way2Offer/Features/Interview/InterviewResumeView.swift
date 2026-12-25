import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

struct InterviewResume: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var storedFile: String
    var fileExtension: String
    var addedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case storedFile = "stored_file"
        case fileExtension = "file_extension"
        case addedAt = "added_at"
    }

    var formatLabel: String {
        switch fileExtension.lowercased() {
        case "pdf": "PDF"
        case "md", "markdown": "Markdown"
        case "txt": "文本"
        case "png", "jpg", "jpeg", "webp": "图片"
        default: fileExtension.uppercased()
        }
    }

    var iconName: String {
        switch fileExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "md", "markdown", "txt": "doc.plaintext"
        case "png", "jpg", "jpeg", "webp": "photo"
        default: "doc"
        }
    }
}

struct InterviewResumesRegistry: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var resumes: [InterviewResume]

    init(schemaVersion: Int = 1, resumes: [InterviewResume] = []) {
        self.schemaVersion = schemaVersion
        self.resumes = resumes
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case resumes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        resumes = try container.decodeIfPresent([InterviewResume].self, forKey: .resumes) ?? []
    }
}

enum InterviewResumes {
    static let allowedExtensions: Set<String> = ["pdf", "md", "markdown", "txt", "png", "jpg", "jpeg", "webp"]
    static let allowedContentTypes: [UTType] = {
        var types: [UTType] = [.pdf, .plainText, .png, .jpeg, .webP]
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        return types
    }()

    static func load(from libraryRoot: URL) throws -> InterviewResumesRegistry {
        let url = libraryRoot.appendingPathComponent(AppStoragePaths.interviewResumesPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return InterviewResumesRegistry()
        }
        return try JSONDecoder().decode(InterviewResumesRegistry.self, from: Data(contentsOf: url))
    }

    static func save(_ registry: InterviewResumesRegistry, to libraryRoot: URL) throws {
        let url = libraryRoot.appendingPathComponent(AppStoragePaths.interviewResumesPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(registry).write(to: url, options: .atomic)
    }

    static func resolvedFileURL(for resume: InterviewResume, libraryRoot: URL) -> URL? {
        guard !resume.storedFile.isEmpty else { return nil }
        let base = libraryRoot.appendingPathComponent(AppStoragePaths.interviewResumesStorageFolder)
            .resolvingSymlinksInPath().standardizedFileURL
        let url = base.appendingPathComponent(resume.storedFile)
            .resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(base.path + "/") else { return nil }
        return url
    }
}

struct InterviewResumeListColumn: View {
    @ObservedObject var store: InterviewStore
    @Binding var selectedID: String?
    var onOpenInNewTab: ((String) -> Void)? = nil
    var onCollapse: (() -> Void)? = nil
    @State private var picker = false
    @State private var dropTargeted = false
    @State private var renaming: InterviewResume?
    @State private var renameText = ""
    @State private var deleting: InterviewResume?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("个人简历").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("\(store.resumes.count) 份").font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                Spacer(minLength: 4)
                Button { picker = true } label: {
                    Label("导入简历", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1).fixedSize()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                if let onCollapse {
                    Button(action: onCollapse) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("收起简历列表")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Rectangle().fill(DQStyle.line).frame(height: 1)

            if store.resumes.isEmpty {
                VStack(spacing: 12) {
                    InterviewEmptyState(
                        icon: "doc.text",
                        title: "还没有导入简历",
                        detail: "支持拖入 PDF、Markdown、文本或图片。"
                    )
                    Button("选择简历文件…") { picker = true }
                        .buttonStyle(DQButtonStyle(prominent: true))
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let orderedIDs = store.resumes.map(\.id)
                List(selection: $selectedID) {
                    ForEach(store.resumes) { resume in
                        HStack(spacing: 8) {
                            Image(systemName: resume.iconName)
                                .font(.system(size: 13))
                                .foregroundStyle(selectedID == resume.id ? .white.opacity(0.9) : DQStyle.accent)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(resume.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                Text("\(resume.formatLabel) · \(String(resume.addedAt.prefix(10)))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(selectedID == resume.id ? .white.opacity(0.82) : DQStyle.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .tag(resume.id)
                    }
                    .onMove { source, dest in
                        guard orderedIDs.count > 1 else { return }
                        var ids = orderedIDs
                        ids.move(fromOffsets: source, toOffset: dest)
                        guard ids != orderedIDs else { return }
                        store.perform { try store.reorderResumes(ids) }
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if let id = ids.first, let resume = store.resumes.first(where: { $0.id == id }) {
                        if let onOpenInNewTab {
                            Button("在新标签页打开") { onOpenInNewTab(resume.id) }
                            Divider()
                        }
                        Button("重命名…") { renameText = resume.title; renaming = resume }
                        Divider()
                        Button("删除简历…", role: .destructive) { deleting = resume }
                    }
                } primaryAction: { ids in
                    if let id = ids.first {
                        onOpenInNewTab?(id)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(dropTargeted ? DQStyle.accent : .clear, lineWidth: 2))
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            importURLs(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .fileImporter(isPresented: $picker, allowedContentTypes: InterviewResumes.allowedContentTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { importURLs(urls) }
        }
        .alert("重命名简历", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("简历名称", text: $renameText)
            Button("取消", role: .cancel) { renaming = nil }
            Button("保存") {
                if let r = renaming { store.perform { try store.renameResume(id: r.id, to: renameText) } }
                renaming = nil
            }
        }
        .confirmationDialog("删除「\(deleting?.title ?? "")」？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let r = deleting {
                    store.perform { try store.deleteResume(id: r.id) }
                    if selectedID == r.id { selectedID = store.resumes.first?.id }
                }
                deleting = nil
            }
        } message: {
            Text("将同时移除软件资料库内保存的这份简历副本。")
        }
    }

    private func importURLs(_ urls: [URL]) {
        store.perform {
            let added = try store.importResumes(urls: urls)
            if let first = added.first { selectedID = first.id }
        }
    }
}

struct InterviewResumeDetailColumn: View {
    @ObservedObject var store: InterviewStore
    let resume: InterviewResume?
    @Binding var focusDetail: Bool
    var onCollapse: (() -> Void)? = nil
    @State private var zoomCommand: PDFZoomCommand?
    @State private var textContent: String?

    private var fileURL: URL? {
        guard let resume, let root = store.root else { return nil }
        return InterviewResumes.resolvedFileURL(for: resume, libraryRoot: root)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let resume, let url = fileURL {
                HStack(spacing: 8) {
                    Image(systemName: resume.iconName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                    Text(resume.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(resume.formatLabel)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                    Spacer(minLength: 4)
                    if resume.fileExtension.lowercased() == "pdf" {
                        HStack(spacing: 2) {
                            Button { zoomCommand = .out } label: { Image(systemName: "minus.magnifyingglass") }
                                .buttonStyle(DQIconButtonStyle()).help("缩小")
                            Button { zoomCommand = .fit } label: { Image(systemName: "1.magnifyingglass") }
                                .buttonStyle(DQIconButtonStyle()).help("适应宽度")
                            Button { zoomCommand = .in } label: { Image(systemName: "plus.magnifyingglass") }
                                .buttonStyle(DQIconButtonStyle()).help("放大")
                        }
                    }
                    Button { NSWorkspace.shared.open(url) } label: {
                        Label("默认应用打开", systemImage: "arrow.up.right.square")
                            .font(.system(size: 11.5)).lineLimit(1).fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    Button { focusDetail.toggle() } label: {
                        Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help(focusDetail ? "还原三栏视图" : "宽屏专注查看")
                    if let onCollapse {
                        Button(action: onCollapse) {
                            Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .help("收起预览栏")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                Rectangle().fill(DQStyle.line).frame(height: 1)

                resumeContent(resume: resume, url: url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                InterviewEmptyState(
                    icon: "doc.text",
                    title: "选择或导入一份简历",
                    detail: ""
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 250, maxWidth: .infinity, maxHeight: .infinity)
        .task(id: resume?.id) {
            guard let resume, let url = fileURL,
                  ["md", "markdown", "txt"].contains(resume.fileExtension.lowercased()) else {
                textContent = nil
                return
            }
            textContent = try? String(contentsOf: url, encoding: .utf8)
        }
    }

    @ViewBuilder
    private func resumeContent(resume: InterviewResume, url: URL) -> some View {
        let ext = resume.fileExtension.lowercased()
        if ext == "pdf" {
            ResumePDFView(url: url, zoomCommand: $zoomCommand)
                .id(resume.id)
        } else if ["png", "jpg", "jpeg", "webp"].contains(ext) {
            ScrollView {
                if let img = NSImage(contentsOf: url) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 880)
                        .padding(20)
                        .frame(maxWidth: .infinity)
                } else {
                    InterviewEmptyState(icon: "photo", title: "无法读取简历图片", detail: "")
                        .padding(40)
                }
            }
            .id(resume.id)
        } else {
            ScrollView {
                InterviewMarkdownView(text: textContent ?? "无法读取文件内容")
                    .textSelection(.enabled)
                    .padding(24)
                    .frame(maxWidth: 820, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .id(resume.id)
        }
    }
}

private enum PDFZoomCommand: Equatable { case `in`, out, fit }

private final class VisibilityAwarePDFView: PDFView {
    override func scrollWheel(with event: NSEvent) {
        guard !isHiddenOrHasHiddenAncestor else { return }
        super.scrollWheel(with: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor else { return nil }
        return super.hitTest(point)
    }
}

private struct ResumePDFView: NSViewRepresentable {
    @Environment(\.isPaneVisible) private var isPaneVisible
    let url: URL
    @Binding var zoomCommand: PDFZoomCommand?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = VisibilityAwarePDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.autoScales = true
        view.backgroundColor = .clear
        AppKitVisibility.sync(view, isVisible: isPaneVisible)
        load(url, into: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        AppKitVisibility.sync(view, isVisible: isPaneVisible)
        if context.coordinator.loadedURL != url {
            load(url, into: view, coordinator: context.coordinator)
        }
        if let cmd = zoomCommand {
            switch cmd {
            case .in:
                view.autoScales = false
                view.scaleFactor = min(view.scaleFactor * 1.15, view.maxScaleFactor)
            case .out:
                view.autoScales = false
                view.scaleFactor = max(view.scaleFactor / 1.15, view.minScaleFactor)
            case .fit:
                view.autoScales = true
            }
            DispatchQueue.main.async { zoomCommand = nil }
        }
    }

    private func load(_ url: URL, into view: PDFView, coordinator: Coordinator) {
        coordinator.loadedURL = url
        view.document = PDFDocument(url: url)
        view.autoScales = true
    }

    final class Coordinator {
        var loadedURL: URL?
    }
}
