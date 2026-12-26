import SwiftUI

/// Transient confirmation bubble shared by every page: drops in from the top,
/// auto-dismisses after a few seconds and closes on click, so notices no longer
/// sit unnoticed at the bottom of a form.
struct DQToast: Equatable {
    enum Kind {
        case success
        case failure
    }
    let id = UUID()
    var text: String
    var kind: Kind = .success
    var actionTitle: String? = nil
    var action: (@MainActor () -> Void)? = nil

    static func == (lhs: DQToast, rhs: DQToast) -> Bool { lhs.id == rhs.id }
}

private struct DQToastCard: View {
    @EnvironmentObject private var store: QuotaStore
    let toast: DQToast
    let dismiss: () -> Void
    private var tint: Color { toast.kind == .success ? DQStyle.success : DQStyle.danger }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 15)).foregroundStyle(tint)
            Text(toast.text).font(.system(size: 13, weight: .medium)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            if let actionTitle = toast.actionTitle, let action = toast.action {
                Button(actionTitle) {
                    dismiss()
                    action()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DQStyle.accent)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 6))
            }
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                .buttonStyle(DQIconButtonStyle()).help(store.text("关闭", "Close"))
        }
        .foregroundStyle(DQStyle.ink)
        .padding(.horizontal, 16).padding(.vertical, 11)
        .frame(maxWidth: 520, alignment: .leading)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
        .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: dismiss)
    }
}

private struct DQToastModifier: ViewModifier {
    @Binding var toast: DQToast?
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let toast {
                DQToastCard(toast: toast) {
                    withAnimation(DQStyle.spring) { self.toast = nil }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding(.top, 8)
                .task(id: toast.id) {
                    let duration: Double = toast.action != nil ? 4.2 : 3.0
                    try? await Task.sleep(for: .seconds(duration))
                    guard !Task.isCancelled else { return }
                    withAnimation(DQStyle.spring) { self.toast = nil }
                }
            }
        }
        .animation(DQStyle.spring, value: toast)
    }
}

extension View {
    /// Host a transient toast: setting the binding to non-nil pops it in from the
    /// top; it clears itself after 3 seconds or on click.
    func dqToast(_ toast: Binding<DQToast?>) -> some View { modifier(DQToastModifier(toast: toast)) }
}
