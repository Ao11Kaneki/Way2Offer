import SwiftUI

struct CategorySheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    let categoryID: UUID?
    @State private var name = ""
    @State private var invalid = false
    @FocusState private var focused: Bool
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: categoryID == nil ? store.text("新建集合", "New collection") : store.text("重命名集合", "Rename collection"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            TextField(store.text("集合名称", "Collection name"), text: $name).focused($focused).dqInput()
                .onChange(of: name) { _, _ in invalid = false }
            if invalid { FieldError(message: store.text("名称为空或已存在。", "The name is empty or already exists.")) }
            HStack(spacing: 10) {
                Spacer()
                Button(store.text("取消", "Cancel")) { dismiss() }.buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Button(store.text("保存", "Save")) {
                    let success = categoryID.map { store.renameCategory($0, to: name) } ?? (store.addCategory(name) != nil)
                    if success { dismiss() } else { invalid = true }
                }.buttonStyle(DQButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(maxWidth: 620, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
        }.background(DQStyle.canvas).scrollBounceBehavior(.basedOnSize)
            .onAppear { if let categoryID { name = store.categoryName(categoryID) }; focused = true }
    }
}

