import AppKit
import SwiftUI

struct InterviewMarkdownImageBlock: View {
    let alt: String
    let source: String
    let libraryRoot: URL?
    @State private var hovering = false
    @State private var showLightbox = false

    private static let maxInlineHeight: CGFloat = 420

    private var captionText: String? {
        let trimmed = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "图片", trimmed.lowercased() != "image" else { return nil }
        return trimmed
    }

    var body: some View {
        let resolvedURL = InterviewQuestionAssets.resolveImageURL(for: source, libraryRoot: libraryRoot)
        if let nsImage = InterviewQuestionAssets.loadImage(for: source, libraryRoot: libraryRoot) {
            let natural = InterviewQuestionAssets.displaySize(for: nsImage)
            let heightScale = natural.height > Self.maxInlineHeight ? (Self.maxInlineHeight / natural.height) : 1.0
            let cappedWidth = max(48, natural.width * heightScale)

            VStack(alignment: .leading, spacing: 5) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: cappedWidth, maxHeight: Self.maxInlineHeight, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .padding(6)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(hovering ? DQStyle.accent.opacity(0.45) : DQStyle.line, lineWidth: 1)
                    )
                    .overlay(alignment: .topTrailing) {
                        if hovering {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.magnifyingglass")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("查看大图")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.68), in: Capsule())
                            .padding(10)
                            .transition(.opacity)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onHover { hovering = $0 }
                    .onTapGesture { showLightbox = true }
                    .help("点击查看大图")

                if let caption = captionText {
                    Text(caption)
                        .font(.system(size: 11.5))
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.leading, 4)
                }
            }
            .padding(.vertical, 4)
            .sheet(isPresented: $showLightbox) {
                InterviewImageLightboxSheet(
                    image: nsImage,
                    title: captionText ?? (resolvedURL?.lastPathComponent ?? source),
                    fileURL: resolvedURL
                )
            }
        } else {
            HStack(spacing: 6) {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                Text("图片未找到：\(source)")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
            .padding(.vertical, 4)
        }
    }
}

private struct InterviewImageLightboxSheet: View {
    let image: NSImage
    let title: String
    let fileURL: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var zoomScale: CGFloat? = nil

    private var naturalSize: CGSize {
        InterviewQuestionAssets.displaySize(for: image)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DQStyle.accent)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(Int(naturalSize.width)) × \(Int(naturalSize.height))")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Button {
                        let base = zoomScale ?? 1.0
                        zoomScale = max(0.25, base - 0.25)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("缩小")

                    Button {
                        zoomScale = nil
                    } label: {
                        Text(zoomScale == nil ? "适应" : "\(Int((zoomScale ?? 1) * 100))%")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .frame(minWidth: 42)
                    }
                    .buttonStyle(DQButtonStyle())
                    .help("适应窗口大小")

                    Button {
                        let base = zoomScale ?? 1.0
                        zoomScale = min(4.0, base + 0.25)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("放大")

                    Button {
                        zoomScale = 1.0
                    } label: {
                        Text("1:1")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(DQButtonStyle())
                    .help("按原始尺寸查看")
                }
                if let fileURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("在访达中显示图片文件")
                }
                Button("关闭") { dismiss() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(DQStyle.surface)
            Rectangle().fill(DQStyle.line).frame(height: 1)

            if let scale = zoomScale {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: naturalSize.width * scale, height: naturalSize.height * scale)
                        .padding(24)
                        .frame(minWidth: 760, minHeight: 540)
                }
                .background(DQStyle.canvas)
            } else {
                GeometryReader { proxy in
                    let pad: CGFloat = 32
                    let availW = max(120, proxy.size.width - pad * 2)
                    let availH = max(120, proxy.size.height - pad * 2)
                    let fitScale = min(1.0, min(availW / max(1, naturalSize.width), availH / max(1, naturalSize.height)))
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: naturalSize.width * fitScale, height: naturalSize.height * fitScale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(DQStyle.canvas)
            }
        }
        .frame(minWidth: 800, idealWidth: 920, minHeight: 600, idealHeight: 680)
    }
}
