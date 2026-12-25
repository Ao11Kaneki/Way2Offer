import AppIntents
import Foundation

struct WidgetJobSheetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sheet / 投递分表"
    static let defaultQuery = WidgetJobSheetQuery()
    static let allID = "__all__"

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct WidgetJobSheetQuery: EntityQuery {
    private func snapshot() -> InterviewWidgetSnapshot? {
        guard let folder = WidgetWorkspace.containerURL() else { return nil }
        return InterviewWidgetSnapshot.load(from: folder)
    }

    private func allOption() -> WidgetJobSheetEntity {
        let isZh = Locale.current.language.languageCode?.identifier == "zh"
        return WidgetJobSheetEntity(id: WidgetJobSheetEntity.allID, name: isZh ? "全部投递表" : "All Sheets")
    }

    func entities(for identifiers: [String]) async throws -> [WidgetJobSheetEntity] {
        let sheets = snapshot()?.sheets ?? []
        return identifiers.compactMap { id in
            if id == WidgetJobSheetEntity.allID { return allOption() }
            return sheets.first { $0.id == id }.map { WidgetJobSheetEntity(id: $0.id, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [WidgetJobSheetEntity] {
        let sheets = snapshot()?.sheets ?? []
        return [allOption()] + sheets.map { WidgetJobSheetEntity(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> WidgetJobSheetEntity? {
        allOption()
    }
}

struct InterviewScheduleWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Application sheet / 投递分表"
    static let description = IntentDescription("Choose which application sheet to display. / 选择小组件展示哪一张投递分表。")
    @Parameter(title: "Sheet / 分表") var sheet: WidgetJobSheetEntity?
}
