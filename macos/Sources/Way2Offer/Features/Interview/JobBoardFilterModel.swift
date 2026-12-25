import Foundation

enum JobBoardFilterOp: String, CaseIterable, Identifiable, Sendable {
    case `in` = "in"
    case notIn = "not_in"
    case contains = "contains"
    case notContains = "not_contains"
    case equals = "equals"
    case gte = "gte"
    case lte = "lte"
    case isEmpty = "is_empty"
    case isNotEmpty = "is_not_empty"

    var id: String { rawValue }

    var usesMultiValues: Bool { self == .in || self == .notIn }
    var usesTextValue: Bool {
        switch self {
        case .contains, .notContains, .equals, .gte, .lte: true
        case .in, .notIn, .isEmpty, .isNotEmpty: false
        }
    }

    func title(isOptionColumn: Bool, isDate: Bool, isNumber: Bool) -> String {
        switch self {
        case .in: isOptionColumn ? "属于所选" : "选已有值"
        case .notIn: isOptionColumn ? "排除所选" : "排除已有值"
        case .contains: isOptionColumn ? "包含文本" : "包含"
        case .notContains: isOptionColumn ? "不包含文本" : "不包含"
        case .equals: isDate ? "等于某天" : "等于"
        case .gte: isDate ? "晚于等于" : (isNumber ? "大于等于" : "≥")
        case .lte: isDate ? "早于等于" : (isNumber ? "小于等于" : "≤")
        case .isEmpty: "为空"
        case .isNotEmpty: "非空"
        }
    }
}

struct JobBoardFilter: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var column: String
    var op: String
    var values: [String]? = nil
    var value: String? = nil

    var filterOp: JobBoardFilterOp { JobBoardFilterOp(rawValue: op) ?? .contains }

    var isEffective: Bool {
        guard !column.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch filterOp {
        case .isEmpty, .isNotEmpty:
            return true
        case .in, .notIn:
            return !(values ?? []).compactMap {
                let s = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            }.isEmpty
        case .contains, .notContains, .equals, .gte, .lte:
            return !(value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func sanitized() -> JobBoardFilter? {
        let col = column.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !col.isEmpty, let parsed = JobBoardFilterOp(rawValue: op.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let cleanID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let fid = cleanID.isEmpty ? "flt-\(UUID().uuidString.prefix(8).lowercased())" : cleanID
        switch parsed {
        case .isEmpty, .isNotEmpty:
            return JobBoardFilter(id: fid, column: col, op: parsed.rawValue, values: nil, value: nil)
        case .in, .notIn:
            var seen: Set<String> = []
            var cleanVals: [String] = []
            for raw in values ?? [] {
                let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !v.isEmpty && seen.insert(v).inserted { cleanVals.append(v) }
            }
            guard !cleanVals.isEmpty else { return nil }
            return JobBoardFilter(id: fid, column: col, op: parsed.rawValue, values: cleanVals, value: nil)
        case .contains, .notContains, .equals, .gte, .lte:
            let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !v.isEmpty else { return nil }
            return JobBoardFilter(id: fid, column: col, op: parsed.rawValue, values: nil, value: v)
        }
    }
}

struct JobBoardFilterChoice: Identifiable, Equatable {
    let id: String      // stored value in filter.values
    let label: String   // display label
    let palette: JobBoardPalette?
    let count: Int
}

extension JobBoardSchema {
    struct FilterColumnMeta {
        let key: String
        let title: String
        let isOption: Bool
        let isDate: Bool
        let isNumber: Bool
    }

    func filterColumnMeta(for key: String) -> FilterColumnMeta {
        if key.hasPrefix("cf:") {
            let fid = String(key.dropFirst(3))
            let field = customFields.first { $0.id == fid }
            let kind = field?.fieldKind ?? .text
            return FilterColumnMeta(
                key: key,
                title: field?.name ?? "自定义字段",
                isOption: kind == .select || kind == .multiSelect,
                isDate: kind == .date,
                isNumber: kind == .number
            )
        }
        let defaults: [String: String] = [
            "company": "公司 / 部门", "role": "岗位", "status": "进度", "location": "地点",
            "channel": "来源", "appliedDate": "时间", "url": "投递链接", "notes": "备注"
        ]
        let title = columnTitle(for: key, fallback: defaults[key] ?? key)
        return FilterColumnMeta(
            key: key,
            title: title,
            isOption: key == "status" || key == "location" || key == "channel",
            isDate: key == "appliedDate",
            isNumber: false
        )
    }

    func supportedFilterOps(for key: String) -> [JobBoardFilterOp] {
        let meta = filterColumnMeta(for: key)
        if meta.isOption { return [.in, .notIn, .contains, .notContains, .isEmpty, .isNotEmpty] }
        if meta.isDate { return [.contains, .gte, .lte, .equals, .isEmpty, .isNotEmpty] }
        if meta.isNumber { return [.equals, .gte, .lte, .contains, .isEmpty, .isNotEmpty] }
        return [.contains, .notContains, .equals, .in, .notIn, .isEmpty, .isNotEmpty]
    }

    func defaultFilterOp(for key: String) -> JobBoardFilterOp {
        supportedFilterOps(for: key).first ?? .contains
    }

    func activeFilters(visibleCustomFieldIDs: Set<String>? = nil) -> [JobBoardFilter] {
        (filters ?? []).compactMap { raw -> JobBoardFilter? in
            guard let f = raw.sanitized() else { return nil }
            if f.column.hasPrefix("cf:") {
                let fid = String(f.column.dropFirst(3))
                guard customFields.contains(where: { $0.id == fid }) else { return nil }
                if let visible = visibleCustomFieldIDs, !visible.contains(fid) { return nil }
            }
            return f
        }
    }

    func matchesAllFilters(_ active: [JobBoardFilter], item: JobApplicationRecord, now: Date = Date()) -> Bool {
        for f in active where !matches(filter: f, item: item, now: now) {
            return false
        }
        return true
    }

    func matches(filter: JobBoardFilter, item: JobApplicationRecord, now: Date = Date()) -> Bool {
        guard let clean = filter.sanitized() else { return true }
        let op = clean.filterOp
        let col = clean.column
        let wantedVals = clean.values ?? []
        let wantedLower = Set(wantedVals.map { $0.lowercased() })
        let q = (clean.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if col == "status" {
            let base = resolveStatusOption(for: item.status)
            let display = resolvedDisplayStatus(for: item, now: now).option
            switch op {
            case .isEmpty: return (item.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .isNotEmpty: return !(item.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .in, .notIn:
                let hit = wantedVals.contains { v in
                    if v.hasPrefix("label:") {
                        let lbl = String(v.dropFirst(6))
                        return display.label.caseInsensitiveCompare(lbl) == .orderedSame
                    }
                    return base.id.caseInsensitiveCompare(v) == .orderedSame
                        || base.label.caseInsensitiveCompare(v) == .orderedSame
                        || display.label.caseInsensitiveCompare(v) == .orderedSame
                }
                return op == .in ? hit : !hit
            case .contains:
                return display.label.localizedCaseInsensitiveContains(q) || base.label.localizedCaseInsensitiveContains(q)
            case .notContains:
                return !display.label.localizedCaseInsensitiveContains(q) && !base.label.localizedCaseInsensitiveContains(q)
            case .equals:
                return display.label.caseInsensitiveCompare(q) == .orderedSame || base.label.caseInsensitiveCompare(q) == .orderedSame
            case .gte, .lte:
                return true
            }
        }

        if col == "location" {
            let opts = resolveLocationOptions(for: item.location)
            return matchMultiValues(opts.map { ($0.id, $0.label) }, raw: item.location ?? "", op: op, wantedLower: wantedLower, q: q)
        }
        if col == "channel" {
            let opt = resolveChannelOption(for: item.channel)
            let vals: [(String, String)] = opt.map { [($0.id, $0.label)] } ?? []
            return matchMultiValues(vals, raw: opt?.label ?? "", op: op, wantedLower: wantedLower, q: q)
        }
        if col == "company" {
            let comp = item.company.trimmingCharacters(in: .whitespacesAndNewlines)
            let dept = (item.department ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let combined = dept.isEmpty ? comp : "\(comp) \(dept)"
            switch op {
            case .isEmpty: return comp.isEmpty && dept.isEmpty
            case .isNotEmpty: return !comp.isEmpty || !dept.isEmpty
            case .in, .notIn:
                let hit = (!comp.isEmpty && wantedLower.contains(comp.lowercased()))
                    || (!dept.isEmpty && wantedLower.contains(dept.lowercased()))
                return op == .in ? hit : !hit
            case .contains: return combined.localizedCaseInsensitiveContains(q)
            case .notContains: return !combined.localizedCaseInsensitiveContains(q)
            case .equals:
                return comp.caseInsensitiveCompare(q) == .orderedSame
                    || dept.caseInsensitiveCompare(q) == .orderedSame
                    || combined.caseInsensitiveCompare(q) == .orderedSame
            case .gte, .lte: return true
            }
        }
        if col == "appliedDate" {
            let info = resolveTimelineColumnDisplay(for: item, now: now)
            let hasExplicitDate = !(item.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !(item.timeline ?? []).isEmpty
            return matchDateValue(sortDate: hasExplicitDate ? info.sortDate : "", displayText: hasExplicitDate ? info.primaryText : "", op: op, q: q)
        }
        if col.hasPrefix("cf:") {
            let fid = String(col.dropFirst(3))
            guard let field = customFields.first(where: { $0.id == fid }) else { return true }
            let raw = (item.customFields?[fid] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            switch field.fieldKind {
            case .select:
                let opt = field.option(for: raw)
                let vals: [(String, String)] = opt.map { [($0.id, $0.label)] } ?? (raw.isEmpty ? [] : [(raw, raw)])
                return matchMultiValues(vals, raw: opt?.label ?? raw, op: op, wantedLower: wantedLower, q: q)
            case .multiSelect:
                let opts = field.resolveMultiOptions(for: raw)
                return matchMultiValues(opts.map { ($0.id, $0.label) }, raw: raw, op: op, wantedLower: wantedLower, q: q)
            case .date:
                let norm = raw.isEmpty ? "" : Self.normalizeTimelineDate(raw)
                return matchDateValue(sortDate: norm, displayText: raw, op: op, q: q)
            case .number:
                return matchNumberValue(raw: raw, op: op, q: q)
            case .text, .note, .url:
                return matchTextValue(raw: raw, op: op, wantedLower: wantedLower, q: q)
            }
        }
        let rawText: String = switch col {
        case "role": item.role
        case "url": item.url ?? ""
        case "notes": item.notes ?? ""
        default: ""
        }
        return matchTextValue(raw: rawText, op: op, wantedLower: wantedLower, q: q)
    }

    private func matchMultiValues(_ pairs: [(String, String)], raw: String, op: JobBoardFilterOp, wantedLower: Set<String>, q: String) -> Bool {
        let joined = pairs.map(\.1).joined(separator: " / ")
        switch op {
        case .isEmpty: return pairs.isEmpty
        case .isNotEmpty: return !pairs.isEmpty
        case .in, .notIn:
            let hit = pairs.contains { wantedLower.contains($0.0.lowercased()) || wantedLower.contains($0.1.lowercased()) }
            return op == .in ? hit : !hit
        case .contains:
            return joined.localizedCaseInsensitiveContains(q) || raw.localizedCaseInsensitiveContains(q)
        case .notContains:
            return !joined.localizedCaseInsensitiveContains(q) && !raw.localizedCaseInsensitiveContains(q)
        case .equals:
            return joined.caseInsensitiveCompare(q) == .orderedSame
                || pairs.contains { $0.0.caseInsensitiveCompare(q) == .orderedSame || $0.1.caseInsensitiveCompare(q) == .orderedSame }
        case .gte, .lte: return true
        }
    }

    private func matchTextValue(raw: String, op: JobBoardFilterOp, wantedLower: Set<String>, q: String) -> Bool {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch op {
        case .isEmpty: return clean.isEmpty
        case .isNotEmpty: return !clean.isEmpty
        case .in: return !clean.isEmpty && wantedLower.contains(clean.lowercased())
        case .notIn: return clean.isEmpty || !wantedLower.contains(clean.lowercased())
        case .contains: return clean.localizedCaseInsensitiveContains(q)
        case .notContains: return !clean.localizedCaseInsensitiveContains(q)
        case .equals: return clean.caseInsensitiveCompare(q) == .orderedSame
        case .gte: return !clean.isEmpty && clean.localizedStandardCompare(q) != .orderedAscending
        case .lte: return !clean.isEmpty && clean.localizedStandardCompare(q) != .orderedDescending
        }
    }

    private func matchDateValue(sortDate: String, displayText: String, op: JobBoardFilterOp, q: String) -> Bool {
        let clean = sortDate.trimmingCharacters(in: .whitespacesAndNewlines)
        switch op {
        case .isEmpty: return clean.isEmpty
        case .isNotEmpty: return !clean.isEmpty
        case .contains:
            return clean.localizedCaseInsensitiveContains(q) || displayText.localizedCaseInsensitiveContains(q)
        case .notContains:
            return !clean.localizedCaseInsensitiveContains(q) && !displayText.localizedCaseInsensitiveContains(q)
        case .equals:
            guard !clean.isEmpty else { return false }
            let target = Self.normalizeTimelineDate(q)
            if target.count > 10 { return clean == target }
            return String(clean.prefix(10)) == String(target.prefix(10)) || displayText == q
        case .gte:
            guard !clean.isEmpty else { return false }
            let target = Self.normalizeTimelineDate(q)
            let lhs = target.count > 10 ? clean : String(clean.prefix(10))
            return lhs >= target
        case .lte:
            guard !clean.isEmpty else { return false }
            let target = Self.normalizeTimelineDate(q)
            let lhs = target.count > 10 ? clean : String(clean.prefix(10))
            return lhs <= target
        case .in, .notIn:
            return true
        }
    }

    private func matchNumberValue(raw: String, op: JobBoardFilterOp, q: String) -> Bool {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch op {
        case .isEmpty: return clean.isEmpty
        case .isNotEmpty: return !clean.isEmpty
        case .contains: return clean.localizedCaseInsensitiveContains(q)
        case .notContains: return !clean.localizedCaseInsensitiveContains(q)
        case .equals:
            if let a = Double(clean), let b = Double(q) { return a == b }
            return clean.caseInsensitiveCompare(q) == .orderedSame
        case .gte:
            guard let a = Double(clean), let b = Double(q) else { return false }
            return a >= b
        case .lte:
            guard let a = Double(clean), let b = Double(q) else { return false }
            return a <= b
        case .in, .notIn:
            return true
        }
    }

    func filterChoices(for column: String, in rows: [JobApplicationRecord], now: Date = Date()) -> [JobBoardFilterChoice] {
        if column == "status" {
            var baseCounts: [String: Int] = [:]
            var displayExtras: [String: (palette: JobBoardPalette, count: Int)] = [:]
            let configuredLabels = Set(statusOptions.map(\.label))
            for r in rows {
                let base = resolveStatusOption(for: r.status)
                baseCounts[base.id, default: 0] += 1
                let disp = resolvedDisplayStatus(for: r, now: now).option
                if !configuredLabels.contains(disp.label) {
                    let prev = displayExtras[disp.label]
                    displayExtras[disp.label] = (disp.palette, (prev?.count ?? 0) + 1)
                }
            }
            var out = statusOptions.map { opt in
                JobBoardFilterChoice(id: opt.id, label: opt.label, palette: opt.palette, count: baseCounts[opt.id] ?? 0)
            }
            for (lbl, info) in displayExtras.sorted(by: { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count > $1.value.count }) {
                out.append(JobBoardFilterChoice(id: "label:\(lbl)", label: lbl, palette: info.palette, count: info.count))
            }
            return out
        }
        if column == "location" {
            return optionChoices(configured: resolvedLocationOptions, rows: rows) { item in
                resolveLocationOptions(for: item.location).map { ($0.id, $0.label, $0.palette) }
            }
        }
        if column == "channel" {
            return optionChoices(configured: channelOptions, rows: rows) { item in
                resolveChannelOption(for: item.channel).map { [($0.id, $0.label, $0.palette)] } ?? []
            }
        }
        if column.hasPrefix("cf:") {
            let fid = String(column.dropFirst(3))
            if let field = customFields.first(where: { $0.id == fid }) {
                if field.fieldKind == .select {
                    return optionChoices(configured: field.resolvedOptions, rows: rows) { item in
                        let raw = (item.customFields?[fid] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !raw.isEmpty else { return [] }
                        if let opt = field.option(for: raw) { return [(opt.id, opt.label, opt.palette)] }
                        return [(raw, raw, JobBoardPalette.stable(for: raw))]
                    }
                }
                if field.fieldKind == .multiSelect {
                    return optionChoices(configured: field.resolvedOptions, rows: rows) { item in
                        field.resolveMultiOptions(for: item.customFields?[fid]).map { ($0.id, $0.label, $0.palette) }
                    }
                }
            }
        }
        return textValueChoices(for: column, in: rows)
    }

    private func optionChoices(
        configured: [JobBoardOption],
        rows: [JobApplicationRecord],
        extract: (JobApplicationRecord) -> [(id: String, label: String, palette: JobBoardPalette)]
    ) -> [JobBoardFilterChoice] {
        var counts: [String: Int] = [:]
        var extras: [String: (label: String, palette: JobBoardPalette, count: Int)] = [:]
        let configuredIDs = Set(configured.map(\.id))
        for r in rows {
            var rowSeen: Set<String> = []
            for entry in extract(r) where rowSeen.insert(entry.id).inserted {
                if configuredIDs.contains(entry.id) {
                    counts[entry.id, default: 0] += 1
                } else {
                    let prev = extras[entry.id]
                    extras[entry.id] = (entry.label, entry.palette, (prev?.count ?? 0) + 1)
                }
            }
        }
        var out = configured.map { opt in
            JobBoardFilterChoice(id: opt.id, label: opt.label, palette: opt.palette, count: counts[opt.id] ?? 0)
        }
        for (id, info) in extras.sorted(by: { $0.value.count == $1.value.count ? $0.value.label < $1.value.label : $0.value.count > $1.value.count }) {
            out.append(JobBoardFilterChoice(id: id, label: info.label, palette: info.palette, count: info.count))
        }
        return out
    }

    private func textValueChoices(for column: String, in rows: [JobApplicationRecord]) -> [JobBoardFilterChoice] {
        var counts: [String: Int] = [:]
        for r in rows {
            let raw: String
            if column.hasPrefix("cf:") {
                raw = r.customFields?[String(column.dropFirst(3))] ?? ""
            } else {
                raw = switch column {
                case "company": r.company
                case "role": r.role
                case "url": r.url ?? ""
                case "notes": r.notes ?? ""
                default: ""
                }
            }
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { counts[clean, default: 0] += 1 }
        }
        return counts
            .sorted { $0.value == $1.value ? $0.key.localizedStandardCompare($1.key) == .orderedAscending : $0.value > $1.value }
            .map { JobBoardFilterChoice(id: $0.key, label: $0.key, palette: nil, count: $0.value) }
    }

    func filterChoiceLabel(for column: String, storedValue: String) -> String {
        if column == "status" {
            if storedValue.hasPrefix("label:") { return String(storedValue.dropFirst(6)) }
            return statusOptions.first(where: { $0.id == storedValue || $0.label == storedValue })?.label ?? storedValue
        }
        if column == "location" {
            return resolvedLocationOptions.first(where: { $0.id == storedValue || $0.label == storedValue })?.label ?? storedValue
        }
        if column == "channel" {
            return channelOptions.first(where: { $0.id == storedValue || $0.label == storedValue })?.label ?? storedValue
        }
        if column.hasPrefix("cf:"),
           let field = customFields.first(where: { $0.id == String(column.dropFirst(3)) }),
           let opt = field.option(for: storedValue) {
            return opt.label
        }
        return storedValue
    }

    func filterPillSummary(for filter: JobBoardFilter) -> String {
        let meta = filterColumnMeta(for: filter.column)
        let title = meta.title
        let raw: String
        switch filter.filterOp {
        case .isEmpty: raw = "\(title) 为空"
        case .isNotEmpty: raw = "\(title) 非空"
        case .in, .notIn:
            let labels = (filter.values ?? []).map { filterChoiceLabel(for: filter.column, storedValue: $0) }
            let preview: String
            if labels.count <= 2 {
                preview = labels.joined(separator: "、")
            } else {
                preview = "\(labels[0])、\(labels[1]) +\(labels.count - 2)"
            }
            raw = filter.filterOp == .in ? "\(title): \(preview)" : "\(title) ≠ \(preview)"
        case .contains: raw = "\(title) 包含 \(filter.value ?? "")"
        case .notContains: raw = "\(title) 不含 \(filter.value ?? "")"
        case .equals: raw = "\(title) = \(filter.value ?? "")"
        case .gte: raw = "\(title) ≥ \(filter.value ?? "")"
        case .lte: raw = "\(title) ≤ \(filter.value ?? "")"
        }
        return raw.count > 18 ? "\(raw.prefix(17))…" : raw
    }
}
