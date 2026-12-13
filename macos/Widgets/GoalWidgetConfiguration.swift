import AppIntents

struct WidgetGoalEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Goal / 目标"
    static let defaultQuery = WidgetGoalQuery()
    var id: String
    var title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct WidgetGoalQuery: EntityQuery {
    private func catalog() -> WidgetGoalCatalog? {
        guard let folder = WidgetWorkspace.containerURL() else { return nil }
        return try? WidgetGoalCatalog.load(from: folder)
    }
    func entities(for identifiers: [String]) async throws -> [WidgetGoalEntity] {
        let goals = catalog()?.goals ?? []
        return identifiers.compactMap { id in
            goals.first { $0.id.uuidString == id }.map { WidgetGoalEntity(id: $0.id.uuidString, title: $0.title) }
        }
    }
    func suggestedEntities() async throws -> [WidgetGoalEntity] {
        (catalog()?.goals ?? []).map { WidgetGoalEntity(id: $0.id.uuidString, title: $0.title) }
    }
    func defaultResult() async -> WidgetGoalEntity? {
        catalog()?.goal(id: nil).map { WidgetGoalEntity(id: $0.id.uuidString, title: $0.title) }
    }
}

struct GoalWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Learning goal / 学习目标"
    static let description = IntentDescription("Choose a goal for this widget. / 为此小组件选择目标。")
    @Parameter(title: "Goal / 目标") var goal: WidgetGoalEntity?
}
