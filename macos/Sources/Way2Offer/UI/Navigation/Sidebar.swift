import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var sync: SyncCoordinator
    @EnvironmentObject private var updates: AppUpdateStore
    @State private var pendingDelete: TaskCategory?
    @State private var draggingCategoryID: String?
    @State private var draggingCategorySection: String?
    @State private var dropTargetCategoryID: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 5) {
                BrandIcon().frame(width: 76, height: 76)
                Text("Way2Offer").font(.system(size: 15, weight: .semibold)).tracking(-0.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 32)
            .padding(.bottom, 20)
            SidebarItem(title: store.text("学习目标", "Goals"), icon: "scope", route: .goals,
                        shortcutHelp: store.text("学习目标 (⌘1)", "Goals (⌘1)"))
            SidebarItem(title: store.text("每日任务", "Daily tasks"), icon: "square.grid.2x2", route: .workspace,
                        count: store.baseline().filter { !$0.isDone }.count,
                        shortcutHelp: store.text("每日任务 (⌘2)", "Daily tasks (⌘2)"))
            SidebarItem(title: store.text("知识库", "Library"), icon: "books.vertical", route: .library,
                        shortcutHelp: store.text("知识库 (⌘3)", "Library (⌘3)"))
            SidebarItem(title: store.text("投递进度", "Applications"), icon: "tablecells", route: .applications,
                        shortcutHelp: store.text("投递进度 (⌘4)", "Applications (⌘4)"))
            SidebarItem(title: store.text("模拟面试", "Interview"), icon: "bubble.left.and.bubble.right", route: .interview,
                        shortcutHelp: store.text("模拟面试 (⌘5)", "Interview (⌘5)"))
            SidebarItem(title: store.text("便签", "Notes"), icon: "note.text", route: .notes,
                        count: noteStore.notes.count,
                        shortcutHelp: store.text("便签 (⌘6)", "Notes (⌘6)"))
            HStack {
                Text(store.text("待办集合", "COLLECTIONS")).font(.system(size: 11, weight: .semibold)).tracking(0.6)
                    .foregroundStyle(DQStyle.secondary).padding(.leading, 25)
                Spacer()
                Button { store.sheet = .newCategory } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).frame(width: 14, height: 14)
                }.buttonStyle(DQIconButtonStyle()).disabled(store.activeGoal == nil)
                    .help(store.text("新建集合 (⇧⌘N)", "New collection (⇧⌘N)"))
                    .accessibilityLabel(store.text("新建集合", "New collection"))
            }.padding(.trailing, 14).padding(.top, 24).padding(.bottom, 7)
            ScrollView {
                let categoryIDs = store.categories.map { $0.id.uuidString }
                let canDragCategories = store.categories.count > 1
                VStack(spacing: 2) {
                    ForEach(store.categories) { category in
                        let idStr = category.id.uuidString
                        SidebarItem(title: category.name, icon: "folder", route: .category(category.id),
                                    count: store.tasks.filter { $0.categoryID == category.id && $0.isLearningActive }.count,
                                    useTapGesture: canDragCategories)
                        .dragReorderable(
                            enabled: canDragCategories,
                            id: idStr,
                            section: "sidebar-categories",
                            orderedIDs: categoryIDs,
                            draggingID: $draggingCategoryID,
                            draggingSection: $draggingCategorySection,
                            dropTargetID: $dropTargetCategoryID
                        ) { nextIDs in
                            let uuids = nextIDs.compactMap(UUID.init(uuidString:))
                            _ = store.reorderCategories(uuids)
                        }
                        .contextMenu {
                            Button { store.sheet = .renameCategory(category.id) } label: {
                                Label(store.text("重命名", "Rename"), systemImage: "pencil")
                            }
                            Divider()
                            Button(role: .destructive) { pendingDelete = category } label: {
                                Label(store.text("删除集合（保留待办）", "Delete collection (keep tasks)"), systemImage: "trash")
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 14)
            if store.route != .workspace, !store.baseline().isEmpty { progressCard }
            Rectangle().fill(DQStyle.line).frame(height: 1).padding(.horizontal, 24).padding(.bottom, 10)
            AppearanceToggle()
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            SidebarItem(title: store.text("设置", "Settings"), icon: "slider.horizontal.3", route: .settings,
                        count: (updates.hasBadge ? 1 : 0) + sync.status.attentionCount,
                        shortcutHelp: store.text("设置 (⌘,)", "Settings (⌘,)"))
                .padding(.bottom, 16)
        }.frame(width: 180).background(DQStyle.surface.ignoresSafeArea())
            .animation(DQStyle.spring, value: store.categories)
            .confirmationDialog(
                store.text("删除集合「\(pendingDelete?.name ?? "")」？", "Delete “\(pendingDelete?.name ?? "")”?"),
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                presenting: pendingDelete
            ) { category in
                Button(store.text("删除", "Delete"), role: .destructive) {
                    if store.route == .category(category.id) { store.route = .workspace }
                    store.deleteCategory(category.id)
                }
            } message: { _ in
                Text(store.text("集合内的待办会移到「未分类」，不会被删除。", "Tasks in this collection move to Uncategorized and are kept."))
            }
    }

    /// Keeps today's progress visible while browsing collections or settings.
    private var progressCard: some View {
        let tasks = store.baseline()
        let done = tasks.filter(\.isDone).count
        let isExcellent = store.data.currentLearningRecord().status == .excellent
        return SidebarProgressCard(
            title: store.text("今日进度", "Today"),
            countText: "\(done)/\(tasks.count)",
            progress: store.progress(),
            tint: isExcellent ? DQStyle.success : DQStyle.accent,
            helpText: store.text("返回工作台", "Back to workspace"),
            action: { store.route = .workspace }
        )
    }
}

private struct SidebarItem: View {
    @EnvironmentObject private var store: QuotaStore
    let title: String
    let icon: String
    let route: Route
    var count: Int? = nil
    var shortcutHelp: String? = nil
    var useTapGesture: Bool = false
    @State private var hovering = false
    private var selected: Bool { store.route == route }
    private var rowBody: some View {
        HStack(spacing: 10) {
            Image(systemName: selected && icon != "slider.horizontal.3" && icon != "scope" && icon != "note.text" ? "\(icon).fill" : icon)
                .font(.system(size: 14, weight: .regular)).frame(width: 19)
            Text(title).font(.system(size: 13, weight: selected ? .medium : .regular)).lineLimit(1)
            Spacer(minLength: 0)
            if let count, count > 0 {
                Text("\(count)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(selected ? DQStyle.accent.opacity(0.14) : DQStyle.line))
                    .contentTransition(.numericText())
            }
        }.padding(.horizontal, 11).padding(.vertical, 8)
            .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? DQStyle.soft : (hovering ? DQStyle.hover : .clear)))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
    var body: some View {
        Group {
            if useTapGesture {
                rowBody
                    .onTapGesture { store.route = route }
                    .accessibilityAddTraits(.isButton)
            } else {
                Button { store.route = route } label: { rowBody }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 10)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.12), value: selected)
            .animation(DQStyle.spring, value: count)
            .help(shortcutHelp ?? title)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Thin animated progress capsule shared by rows and summaries.
struct ProgressBar: View {
    let value: Double
    var tint: Color = DQStyle.accent
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(DQStyle.line)
                Capsule().fill(tint).frame(width: max(value > 0 ? height : 0, proxy.size.width * min(max(value, 0), 1)))
            }
        }.frame(height: height)
            .animation(DQStyle.spring, value: value)
            .accessibilityHidden(true)
    }
}

private struct AppearanceToggle: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(DQAppearance.storageKey) private var stored = ""

    private var isDark: Bool {
        stored == DQAppearance.dark.rawValue || (stored.isEmpty && colorScheme == .dark)
    }

    var body: some View {
        HStack(spacing: 2) {
            option(title: store.text("浅色", "Light"), icon: "sun.max", active: !isDark) {
                DQAppearance.apply(.light)
            }
            option(title: store.text("深色", "Dark"), icon: "moon", active: isDark) {
                DQAppearance.apply(.dark)
            }
        }
        .padding(2)
        .background(DQStyle.track, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line.opacity(0.6), lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(store.text("外观模式", "Appearance"))
    }

    private func option(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        AppearanceOptionButton(title: title, icon: icon, active: active, action: action)
    }
}

private struct SidebarProgressCard: View {
    let title: String
    let countText: String
    let progress: Double
    let tint: Color
    let helpText: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.ink)
                    Spacer()
                    Text(countText).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(DQStyle.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(hovering ? DQStyle.accent : DQStyle.secondary.opacity(0.65))
                }
                ProgressBar(value: progress, tint: tint)
            }
            .padding(10)
            .dqCard(radius: 9, fill: hovering ? DQStyle.hover : DQStyle.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(hovering ? DQStyle.accent.opacity(0.32) : Color.clear)
                    .allowsHitTesting(false)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.bottom, 12)
        .help(helpText)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct AppearanceOptionButton: View {
    let title: String
    let icon: String
    let active: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: active ? "\(icon).fill" : icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(active ? DQStyle.accent : (hovering ? DQStyle.ink : DQStyle.secondary))
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? DQStyle.ink : (hovering ? DQStyle.ink : DQStyle.secondary))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(DQStyle.surface)
                        .shadow(color: DQStyle.shadow, radius: 1.5, y: 0.5)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(DQStyle.hover)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
