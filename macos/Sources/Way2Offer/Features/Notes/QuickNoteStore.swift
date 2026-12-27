import AppKit
import Foundation
import SwiftUI

struct QuickNote: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String = ""
    var content: String = ""
    /// Local calendar day (`yyyy-MM-dd`) used for date-based organization.
    var dayKey: String
    var pinned: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id, title, content, dayKey, pinned, createdAt, updatedAt
    }

    init(
        id: UUID = UUID(),
        title: String = "",
        content: String = "",
        dayKey: String,
        pinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.dayKey = dayKey
        self.pinned = pinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        dayKey = try c.decode(String.self, forKey: .dayKey)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedContent: String {
        content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool {
        trimmedTitle.isEmpty && trimmedContent.isEmpty
    }

    var displayTitle: String {
        if !trimmedTitle.isEmpty { return trimmedTitle }
        if let firstLine = trimmedContent.split(whereSeparator: \.isNewline).first {
            let line = String(firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { return String(line.prefix(36)) }
        }
        return "无标题便签"
    }

    var previewText: String {
        let text = trimmedContent.replacingOccurrences(of: "\n", with: " ")
        return text.isEmpty ? "暂无内容" : String(text.prefix(100))
    }
}

struct QuickNoteDayGroup: Identifiable, Equatable, Sendable {
    let dayKey: String
    let notes: [QuickNote]
    var id: String { dayKey }
}

private struct QuickNoteDocument: Codable {
    var version: Int = 1
    var notes: [QuickNote] = []
}

@MainActor
final class QuickNoteStore: ObservableObject {
    @Published private(set) var notes: [QuickNote] = []
    @Published var errorMessage: String?

    private(set) var storageURL: URL
    private(set) var canSave = true
    var onNotesSaved: (() -> Void)?
    private var suppressSyncCallbacks = false
    private var pendingSaveTask: Task<Void, Never>?
    nonisolated(unsafe) private var terminateObserver: NSObjectProtocol?

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let savedFolder = UserDefaults.standard.string(forKey: AppStoragePaths.workspaceLocationDefaultsKey)
            let folder = savedFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? AppStoragePaths.defaultWorkspaceFolder
            self.storageURL = folder.appendingPathComponent(AppStoragePaths.quickNotesFileName)
        }
        load()
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.flushPendingSave() }
        }
    }

    deinit {
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
    }

    private static var gregorianCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Calendar.current.timeZone
        return cal
    }

    static func dayKey(for date: Date, calendar: Calendar = QuickNoteStore.gregorianCalendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func date(from dayKey: String, calendar: Calendar = QuickNoteStore.gregorianCalendar) -> Date? {
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func dayDisplayTitle(for dayKey: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        let todayKey = Self.dayKey(for: now, calendar: calendar)
        if dayKey == todayKey { return "今天 · \(dayKey)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           dayKey == Self.dayKey(for: yesterday, calendar: calendar) {
            return "昨天 · \(dayKey)"
        }
        if let date = Self.date(from: dayKey, calendar: calendar) {
            let weekday = date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_Hans_CN")))
            return "\(dayKey) \(weekday)"
        }
        return dayKey
    }

    var allDayKeys: [String] {
        Array(Set(notes.map(\.dayKey))).sorted(by: >)
    }

    func todayCount(now: Date = Date()) -> Int {
        let today = Self.dayKey(for: now)
        return notes.filter { $0.dayKey == today }.count
    }

    func note(id: UUID) -> QuickNote? {
        notes.first { $0.id == id }
    }

    private func matches(_ note: QuickNote, query: String, filterDayKey: String? = nil) -> Bool {
        if let filterDayKey, !filterDayKey.isEmpty, note.dayKey != filterDayKey { return false }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return note.title.localizedCaseInsensitiveContains(trimmed)
            || note.content.localizedCaseInsensitiveContains(trimmed)
            || note.dayKey.localizedCaseInsensitiveContains(trimmed)
    }

    func pinnedNotes(matching query: String = "", filterDayKey: String? = nil) -> [QuickNote] {
        notes
            .filter { $0.pinned && matches($0, query: query, filterDayKey: filterDayKey) }
            .sorted {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                return $0.createdAt > $1.createdAt
            }
    }

    func dayGroups(matching query: String = "", filterDayKey: String? = nil, excludePinned: Bool = false) -> [QuickNoteDayGroup] {
        let filtered = notes.filter { note in
            if excludePinned && note.pinned { return false }
            return matches(note, query: query, filterDayKey: filterDayKey)
        }
        let grouped = Dictionary(grouping: filtered, by: \.dayKey)
        return grouped.keys.sorted(by: >).map { key in
            let items = (grouped[key] ?? []).sorted {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                return $0.createdAt > $1.createdAt
            }
            return QuickNoteDayGroup(dayKey: key, notes: items)
        }
    }

    @discardableResult
    func createNote(title: String = "", content: String = "", dayKey: String? = nil, now: Date = Date()) -> QuickNote {
        let resolvedDayKey = (dayKey?.isEmpty == false ? dayKey! : Self.dayKey(for: now))
        let note = QuickNote(
            title: title,
            content: content,
            dayKey: resolvedDayKey,
            createdAt: now,
            updatedAt: now
        )
        notes.insert(note, at: 0)
        saveImmediately()
        return note
    }

    func updateNote(id: UUID, title: String? = nil, content: String? = nil, dayKey: String? = nil, now: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        var updated = notes[index]
        var changed = false
        if let title, updated.title != title {
            updated.title = title
            changed = true
        }
        if let content, updated.content != content {
            updated.content = content
            changed = true
        }
        if let dayKey, !dayKey.isEmpty, updated.dayKey != dayKey {
            updated.dayKey = dayKey
            changed = true
        }
        guard changed else { return }
        updated.updatedAt = now
        notes[index] = updated
        scheduleSave()
    }

    func togglePinned(id: UUID) {
        guard let current = note(id: id) else { return }
        setPinned(id: id, pinned: !current.pinned)
    }

    func setPinned(id: UUID, pinned: Bool) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].pinned != pinned else { return }
        notes[index].pinned = pinned
        saveImmediately()
    }

    func deleteNote(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes.remove(at: index)
        saveImmediately()
    }

    func deleteNotes(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        notes.removeAll { ids.contains($0.id) }
        saveImmediately()
    }

    func flushPendingSave() {
        guard pendingSaveTask != nil else { return }
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        persist()
    }

    private func scheduleSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.pendingSaveTask = nil
            self?.persist()
        }
    }

    private func saveImmediately() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        persist()
    }

    func exportJSONData() throws -> Data {
        flushPendingSave()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(QuickNoteDocument(notes: notes))
    }

    func applyRemoteNotes(from data: Data) throws {
        let prev = suppressSyncCallbacks
        suppressSyncCallbacks = true
        defer { suppressSyncCallbacks = prev }
        try replaceAllNotes(from: data)
    }

    func replaceAllNotes(from data: Data) throws {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let doc = try decoder.decode(QuickNoteDocument.self, from: data)
        canSave = true
        notes = doc.notes
        persist()
        if let err = errorMessage {
            throw NSError(domain: "Way2Offer.QuickNotes", code: 1, userInfo: [NSLocalizedDescriptionKey: err])
        }
    }

    func relocate(to folder: URL) throws {
        flushPendingSave()
        let destination = folder.appendingPathComponent(AppStoragePaths.quickNotesFileName)
        guard destination.standardizedFileURL != storageURL.standardizedFileURL else { return }
        if canSave {
            let bytes = try exportJSONData()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try bytes.write(to: destination, options: .atomic)
        }
        storageURL = destination
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            canSave = true
            notes = []
            return
        }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let doc = try decoder.decode(QuickNoteDocument.self, from: data)
            canSave = true
            notes = doc.notes
            errorMessage = nil
        } catch {
            canSave = false
            errorMessage = "读取便签失败，原文件已保留：\(error.localizedDescription)"
        }
    }

    private func persist() {
        guard canSave else { return }
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(QuickNoteDocument(notes: notes))
            try data.write(to: storageURL, options: .atomic)
            errorMessage = nil
            if !suppressSyncCallbacks {
                onNotesSaved?()
            }
        } catch {
            errorMessage = "保存便签失败：\(error.localizedDescription)"
        }
    }
}
