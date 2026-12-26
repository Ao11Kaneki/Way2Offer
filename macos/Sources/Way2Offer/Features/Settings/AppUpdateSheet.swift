import AppKit
import SwiftUI

struct AppUpdateSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var updates: AppUpdateStore

    var body: some View {
        if let info = updates.info {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    FormHeading(title: store.text("发现新版本 v\(info.latestVersion)", "New Version v\(info.latestVersion)"))
                    Spacer()
                    Button { updates.dismissPopup() } label: { Image(systemName: "xmark") }
                        .buttonStyle(DQIconButtonStyle())
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel(store.text("关闭", "Close"))
                }

                Text("v\(info.currentVersion) → v\(info.latestVersion)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(DQStyle.soft, in: Capsule())

                if let notes = info.releaseNotes, !notes.isEmpty {
                    ScrollView {
                        Text(DQLinkified.attributed(notes))
                            .font(.system(size: 12.5))
                            .lineSpacing(4)
                            .foregroundStyle(DQStyle.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(minHeight: 100, maxHeight: 240)
                    .dqCard(radius: 10)
                }

                Toggle(store.text("不再自动弹窗", "Don't pop up automatically"), isOn: $updates.suppressPopup)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DQStyle.secondary)

                HStack(spacing: 8) {
                    Spacer()
                    Button(store.text("稍后", "Later")) {
                        updates.dismissPopup()
                    }
                    .buttonStyle(DQButtonStyle())

                    if let dmg = info.dmgDownloadURL, let dmgURL = URL(string: dmg) {
                        Button(store.text("查看详情", "Release notes")) {
                            if let url = URL(string: info.releaseURL) {
                                NSWorkspace.shared.open(url)
                            }
                            updates.dismissPopup()
                        }
                        .buttonStyle(DQButtonStyle())

                        Button {
                            NSWorkspace.shared.open(dmgURL)
                            updates.dismissPopup()
                        } label: {
                            Label(store.text("下载安装包", "Download DMG"), systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                    } else {
                        Button {
                            if let url = URL(string: info.releaseURL) {
                                NSWorkspace.shared.open(url)
                            }
                            updates.dismissPopup()
                        } label: {
                            Label(store.text("前往下载", "Download"), systemImage: "arrow.up.right")
                        }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
            .padding(22)
            .frame(width: 460)
            .background(DQStyle.canvas)
        }
    }
}
