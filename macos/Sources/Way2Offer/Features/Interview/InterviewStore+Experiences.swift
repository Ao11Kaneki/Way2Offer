import SwiftUI
import AppKit

struct InterviewExperienceBootstrapOptions: Equatable, Sendable {
    var domain: InterviewProjectDomain = .backend
    var stage: InterviewBootstrapStage = .outline
    var questionCount: Int = 12
    var focusMix: InterviewExperienceFocusMix = .balanced
    var alignResume: Bool = true
    var includeSVG: Bool = true
    var extraFocus: String = ""
}

extension InterviewStore {
    @discardableResult
    func registerExperience(
        name: String,
        kind: InterviewExperienceKind,
        prefix: String,
        company: String = "",
        team: String = "",
        role: String = "",
        period: String = "",
        workspaceRoot: String = "",
        confidentiality: InterviewExperienceConfidentiality = .sanitized,
        techStack: [String] = [],
        ownership: String = ""
    ) throws -> String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmedName.isEmpty else { throw InterviewError.message("请输入实习/正职名称。") }
        guard !trimmedName.contains("/") && !trimmedName.contains(":") else {
            throw InterviewError.message("经历名称不能包含 / 或 : 字符。")
        }
        guard normalizedPrefix.range(of: #"^[A-Z][A-Z0-9]*$"#, options: .regularExpression) != nil else {
            throw InterviewError.message("题号前缀必须以大写字母开头，仅含大写字母和数字（如 SX1、WK）。")
        }
        let (repo, original) = try editableBank()
        var registered = original.records("experiences")
        let allPrefixes = Set(
            registered.map { $0.text("prefix").uppercased() }
            + original.records("projects").map { $0.text("prefix").uppercased() }
            + ["BG", "ALG", "CT", "PI"]
        )
        guard !allPrefixes.contains(normalizedPrefix) else {
            throw InterviewError.message("题号前缀「\(normalizedPrefix)」已被占用或为系统保留前缀，请换一个前缀。")
        }
        guard !registered.contains(where: { $0.text("name").caseInsensitiveCompare(trimmedName) == .orderedSame }) else {
            throw InterviewError.message("同名实习/正职「\(trimmedName)」已登记。")
        }
        let slugBase = trimmedName.lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        var experienceID = slugBase.isEmpty ? "exp-\(normalizedPrefix.lowercased())" : slugBase
        let existingIDs = Set(registered.map { $0.text("id") } + original.records("projects").map { $0.text("id") })
        if existingIDs.contains(experienceID) { experienceID += "-" + normalizedPrefix.lowercased() }

        var entry: InterviewRecord = [
            "id": .string(experienceID),
            "name": .string(trimmedName),
            "kind": .string(kind.rawValue),
            "prefix": .string(normalizedPrefix),
            "confidentiality": .string(confidentiality.rawValue)
        ]
        let fields: [(String, String)] = [
            ("company", company), ("team", team), ("role", role), ("period", period),
            ("workspace_root", workspaceRoot), ("ownership", ownership)
        ]
        for (k, v) in fields {
            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { entry[k] = .string(trimmed) }
        }
        let cleanedStack = techStack.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !cleanedStack.isEmpty { entry["tech_stack"] = .strings(cleanedStack) }

        registered.append(entry)
        var bank = original
        bank["experiences"] = .array(registered.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "\(kind.title)「\(trimmedName)」已登记，现在可复制建库指令交给外部 Agent。")
        return experienceID
    }

    func updateExperience(id: String, name: String? = nil, workspaceRoot: String? = nil, confidentiality: InterviewExperienceConfidentiality? = nil) throws {
        let (repo, original) = try editableBank()
        var registered = original.records("experiences")
        guard let idx = registered.firstIndex(where: { $0.text("id") == id }) else {
            throw InterviewError.message("未找到该实习/正职经历。")
        }
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":") else {
                throw InterviewError.message("经历名称不能为空且不能包含 / 或 : 字符。")
            }
            registered[idx]["name"] = .string(trimmed)
        }
        if let workspaceRoot {
            registered[idx]["workspace_root"] = .string(workspaceRoot.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let confidentiality {
            registered[idx]["confidentiality"] = .string(confidentiality.rawValue)
        }
        var bank = original
        bank["experiences"] = .array(registered.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "实习/正职信息已更新。")
    }

    func deleteExperience(id: String, removeAssociatedQuestions: Bool = true) throws {
        let (repo, original) = try editableBank()
        let activeIDs = Set(original.records("questions").filter { $0.text("section") == "实习/正职" && $0.text("experience_id") == id }.map { $0.text("id") })
        guard !sessions.contains(where: { $0.active && ($0.events.contains { activeIDs.contains($0.questionID) } || $0.plan?.items.contains(where: { activeIDs.contains($0) }) == true) }) else {
            throw InterviewError.message("该经历有题目正在面试中使用，请先结束该场面试。")
        }
        var bank = original
        let remaining = original.records("experiences").filter { $0.text("id") != id }
        guard remaining.count != original.records("experiences").count else { return }
        bank["experiences"] = .array(remaining.map(InterviewValue.object))
        if removeAssociatedQuestions {
            Self.removeQuestions(ids: activeIDs, from: &bank)
        }
        if case .array = bank["personal_interviews"] {
            bank["personal_interviews"] = .array(bank.records("personal_interviews").map { iv -> InterviewValue in
                var copy = iv
                let eids = copy.strings("experience_ids")
                if eids.contains(id) { copy["experience_ids"] = .strings(eids.filter { $0 != id }) }
                if case .array = copy["items"] {
                    let updatedItems = copy.records("items").map { itemRec -> InterviewValue in
                        var item = PersonalInterviewItem(raw: itemRec)
                        item.experienceIDs.removeAll { $0 == id }
                        return .object(item.record)
                    }
                    copy["items"] = .array(updatedItems)
                }
                return .object(copy)
            })
        }
        try saveBank(bank, reason: .delete, repository: repo)
        var docRegistry = (try? InterviewExperienceDocs.load(from: repo.root)) ?? InterviewExperienceDocsRegistry()
        let removedDocs = docRegistry.documents.filter { $0.experienceID == id }
        if !removedDocs.isEmpty {
            for doc in removedDocs {
                removeCopiedExperienceDocFiles(for: doc, libraryRoot: repo.root)
            }
            docRegistry.documents.removeAll { $0.experienceID == id }
            try InterviewExperienceDocs.save(docRegistry, to: repo.root)
        }
        bankDidChange(message: "实习/正职经历及关联文档已移除。")
    }

    private func removeCopiedExperienceDocFiles(for doc: InterviewExperienceDoc, libraryRoot: URL) {
        guard doc.mode == .copied else { return }
        let fm = FileManager.default
        if let fileURL = InterviewExperienceDocs.resolvedSourceURL(for: doc, libraryRoot: libraryRoot) {
            try? fm.removeItem(at: fileURL)
        }
        let assetsDir = libraryRoot
            .appendingPathComponent(AppStoragePaths.interviewExperienceDocsStorageFolder, isDirectory: true)
            .appendingPathComponent(InterviewExperienceDocs.assetsDirectory, isDirectory: true)
            .appendingPathComponent(doc.id, isDirectory: true)
        if fm.fileExists(atPath: assetsDir.path) {
            try? fm.removeItem(at: assetsDir)
        }
    }

    func initializeExperienceWorkspace(at folder: URL) throws {
        let fm = FileManager.default
        let subdirs = ["01_简历与总结", "02_方案与设计", "03_代码与脚本", "04_数据与复盘", "05_图表与素材"]
        for name in subdirs {
            try fm.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let guideURL = folder.appendingPathComponent("放入素材说明.md")
        if !fm.fileExists(atPath: guideURL.path) {
            let guide = """
            # 实习/正职素材工作区指南

            本目录仅供外部 Agent **只读扫描**，不会修改你的原始资料。可按需把对应素材放入下列文件夹（也可直接平铺放置）：

            - `01_简历与总结/`：简历上这段经历的 bullet、转正答辩稿、周报/月报总结（`.md`/`.txt`/`.pdf`）
            - `02_方案与设计/`：脱敏后的技术方案 RFC、PRD、架构说明、状态机或接口契约
            - `03_代码与脚本/`：允许保存的脱敏核心代码片段、工具脚本、`git log` / PR 描述摘要、Demo 复现
            - `04_数据与复盘/`：压测报告、上线前后核心指标对比、线上故障 Postmortem、踩坑与取舍笔记
            - `05_图表与素材/`：脱敏架构图、流程图、监控曲线图（`.svg`/`.png`/`.jpg`/`.mmd`）
            """
            try guide.write(to: guideURL, atomically: true, encoding: .utf8)
        }
        notice = "已在工作区初始化 5 个标准素材目录与说明文件。"
    }

    func experienceDocs(for experienceID: String) -> [InterviewExperienceDoc] {
        experienceDocs.documents.filter { $0.experienceID == experienceID }
    }

    func addExperienceDocs(experienceID: String, urls: [URL], mode: InterviewProjectDocMode) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        guard experiences.contains(where: { $0.text("id") == experienceID }) else {
            throw InterviewError.message("未找到目标实习/正职记录，请刷新后重试。")
        }
        guard !urls.isEmpty else { return }
        var registry = try InterviewExperienceDocs.load(from: repo.root)
        let fm = FileManager.default
        let storageDir = repo.root.appendingPathComponent(AppStoragePaths.interviewExperienceDocsStorageFolder)
        var addedCount = 0

        for url in urls {
            let standardized = url.resolvingSymlinksInPath().standardizedFileURL
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir), !isDir.boolValue else {
                throw InterviewError.message("找不到文档文件：\(url.lastPathComponent)")
            }
            _ = try String(contentsOf: standardized, encoding: .utf8)
            if mode == .linked,
               registry.documents.contains(where: { $0.experienceID == experienceID && $0.mode == .linked && $0.sourcePath == standardized.path }) {
                continue
            }
            let docID = UUID().uuidString.lowercased()
            let title = standardized.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTitle = title.isEmpty ? "实习/正职文档" : title
            var storedFile: String?
            var sourcePath: String?
            switch mode {
            case .linked:
                sourcePath = standardized.path
            case .copied:
                try fm.createDirectory(at: storageDir, withIntermediateDirectories: true)
                let filename = "\(docID).md"
                let destination = storageDir.appendingPathComponent(filename)
                let rawText = try String(contentsOf: standardized, encoding: .utf8)
                let wsRoot: URL? = {
                    guard let raw = experiences.first(where: { $0.text("id") == experienceID })?.text("workspace_root").trimmingCharacters(in: .whitespacesAndNewlines),
                          !raw.isEmpty else { return nil }
                    let u = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL
                    return standardized.path.hasPrefix(u.path + "/") ? u : nil
                }()
                let rewritten = InterviewProjectDocs.rewriteLocalImages(
                    in: rawText, sourceFileURL: standardized, docFolder: docID, allowedRoot: wsRoot,
                    exportDirectory: InterviewBankExport.experienceDocsDirectory
                )
                for (assetRel, assetURL) in rewritten.assets {
                    let assetSuffix = assetRel.replacingOccurrences(of: "\(InterviewBankExport.experienceDocsDirectory)/", with: "")
                    let destAsset = storageDir.appendingPathComponent(assetSuffix)
                    try fm.createDirectory(at: destAsset.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data(contentsOf: assetURL).write(to: destAsset, options: .atomic)
                }
                try Data(rewritten.markdown.utf8).write(to: destination, options: .atomic)
                storedFile = filename
            }
            registry.documents.append(InterviewExperienceDoc(
                id: docID, experienceID: experienceID, title: safeTitle, mode: mode,
                sourcePath: sourcePath, storedFile: storedFile, addedAt: InterviewClock.timestamp()
            ))
            addedCount += 1
        }
        guard addedCount > 0 else { notice = "所选文档已关联。"; return }
        try InterviewExperienceDocs.save(registry, to: repo.root)
        try syncExperienceDocsAfterRegistryEdit(registry: registry, repo: repo, message: "已登记 \(addedCount) 份实习/正职文档。")
    }

    func removeExperienceDoc(id: String) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        var registry = try InterviewExperienceDocs.load(from: repo.root)
        guard let idx = registry.documents.firstIndex(where: { $0.id == id }) else { return }
        let removed = registry.documents.remove(at: idx)
        removeCopiedExperienceDocFiles(for: removed, libraryRoot: repo.root)
        try InterviewExperienceDocs.save(registry, to: repo.root)
        try syncExperienceDocsAfterRegistryEdit(registry: registry, repo: repo, message: "已移除实习/正职文档「\(removed.title)」，源文件未改动。")
    }

    func setExperienceDocsLinkQuestions(_ enabled: Bool) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        var registry = try InterviewExperienceDocs.load(from: repo.root)
        if registry.linkQuestions == enabled { return }
        registry.linkQuestions = enabled
        try InterviewExperienceDocs.save(registry, to: repo.root)
        try syncExperienceDocsAfterRegistryEdit(
            registry: registry, repo: repo,
            message: enabled ? "已开启实习/正职文档题号自动转双链。" : "已关闭实习/正职文档题号自动转双链。"
        )
    }

    private func syncExperienceDocsAfterRegistryEdit(registry: InterviewExperienceDocsRegistry, repo: InterviewRepository, message: String) throws {
        try reload()
        if outputFolder == nil, syncSections.contains(.experienceDocs) {
            _ = try InterviewExperienceDocs.sync(
                registry: registry, libraryRoot: repo.root, destination: repo.exportFolder(config: config),
                questions: questions, projects: projects, experiences: experiences, catalog: topicCatalog, groupOrder: groupOrder
            )
        }
        scheduleSync(message: message)
    }

    func experienceBootstrapPrompt(
        experienceID: String? = nil,
        mode: InterviewProjectBootstrapMode = .docsAndBank,
        options: InterviewExperienceBootstrapOptions = .init()
    ) -> String? {
        guard let root else { return nil }
        let targets: [InterviewRecord] = experienceID.map { id in
            experiences.filter { $0.text("id") == id }
        } ?? experiences

        let expSummary: String
        if targets.isEmpty {
            expSummary = "（尚未登记实习/正职：请先向我确认名称、类型 internship/full_time、唯一题号前缀、工作区素材目录与脱敏等级并登记到 bank.json 的 experiences。）"
        } else {
            expSummary = targets.map { e in
                let eid = e.text("id")
                let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                let conf = InterviewExperienceConfidentiality(rawValue: e.text("confidentiality")) ?? .sanitized
                let ws = e.text("workspace_root").isEmpty ? "（未填写，请先向我确认素材路径）" : e.text("workspace_root")
                let meta = [e.text("company"), e.text("team"), e.text("role"), e.text("period")].filter { !$0.isEmpty }.joined(separator: " · ")
                let owner = e.text("ownership")
                let docs = experienceDocs.documents.filter { $0.experienceID == eid }
                let docNote = docs.isEmpty ? "未登记文档" : "已登记文档：" + docs.map(\.title).joined(separator: "、")
                return "- [\(kind)] \(e.text("name"))（id: \(eid)，前缀: \(e.text("prefix"))，脱敏: \(conf.title)，工作区: \(ws)，\(docNote)\(meta.isEmpty ? "" : "，背景: \(meta)")\(owner.isEmpty ? "" : "，个人职责: \(owner)")）"
            }.joined(separator: "\n")
        }

        let skillPath = root.appendingPathComponent(".agents/skills/way2offer-experience-bootstrap/SKILL.md").path
        let profilePath = root.appendingPathComponent(".agents/skills/way2offer-project-bootstrap/profiles/\(options.domain.profileFileName)").path
        let agentRulePath = root.appendingPathComponent("AGENT.md").path
        let formatRulePath = root.appendingPathComponent("资料格式.md").path
        let bankSchemaPath = root.appendingPathComponent("schemas/bank.schema.json").path
        let expDocsSchemaPath = root.appendingPathComponent("schemas/experience-docs.schema.json").path
        let count = min(max(options.questionCount, 5), 30)
        let focus = options.extraFocus.trimmingCharacters(in: .whitespacesAndNewlines)
        let svgLine = options.includeSVG ? "开启（参考 templates/assets/ 手写脱敏循环动画 SVG，存同级 assets/，Markdown 用 ./assets/xxx.svg 引用）" : "关闭（仅用纵向 Mermaid 链路/时序图与文字表格，加快执行）"
        let resumeLine = options.alignResume ? "开启（核对工作区简历片段或「个人简历/」，输出简历 Bullet ↔ 题号映射表）" : "关闭（跳过简历核对与映射表）"
        let confNote = targets.count == 1
            ? (InterviewExperienceConfidentiality(rawValue: targets[0].text("confidentiality")) ?? .sanitized).guidance
            : "严格遵守每段经历登记的 confidentiality 脱敏等级，绝不泄露真实表名、内网地址与未脱敏商业数据。"

        let stageGoal: String = switch options.stage {
        case .outline:
            "仅执行「阶段 1 · 材料测绘与定制化大纲」：只读扫描工作区全部素材（方案、周报答辩稿、脱敏代码/PR、压测与故障复盘），基于输入素材的真实业务与技术脉络自由定制最契合的文档章节架构（不套用固定框、不复刻项目文档“置身事内/置身事外”结构），同步规划 Mermaid 链路/时序图、动画 SVG 落点（\(svgLine)）、\(count) 题清单及「待确认事实清单」，保存至「实习正职文档/<名称>-测绘大纲.md」，本步不改 bank.json，等我确认后再继续。"
        case .docs:
            "仅执行「阶段 2 · 定制化全景复盘文档」：结合大纲与输入素材自由组织文档章节架构（参考 templates/实习正职复盘文档模板.md 的细节深度与排版规范，不复刻“置身事内/置身事外”结构，完全按素材定制）；对齐项目文档的细节与可视化标准——配脱敏 Mermaid 架构/链路/时序图、核心机制反问与 Trade-off、素材含脱敏代码/配置时摘录 3–8 行配单行中文注释、每块末尾附指标/状态速查小表、用标准 `> 📌 **面试呼应**` 卡片 100% 覆盖全部活跃题号并严守防撞号五级标题与空行规范；按 schemas/experience-docs.schema.json 登记到 data/experience-docs.json（copied 模式 stored_file 仅填相对实习正职文档/的文件名且含 added_at），动画 SVG：\(svgLine)。"
        case .bank:
            "仅执行「阶段 3 · 取证写入双层题库与验收」：生成 \(count) 道高质量「实习/正职」题写入 data/bank.json（section 为 \"实习/正职\"，填 experience_id，project_id 为 null，seen_in 为 []）；严格按 AGENT.md 双层答案规范同步写齐 `memorization_answer`（口述速答：220–320 字口语当量第一人称自然口语短段，约 1 分钟说完、忌大纲体）与 `answer`（详细解析：300–900 字，末尾附 `**注意**` 或 `**复盘**`）及至少 2 条深挖追问 `followups`（先备份且不写 .export-pending.json）；若已登记文档缺少对应章节与 `> 📌 **面试呼应**` 卡片须同步补齐，最后运行 python3 tools/library.py validate --check-doc-coverage 校验通过。"
        case .allInOne:
            "执行「一步全流程（\(mode.title)）」：按顺序完成材料测绘、\(mode == .bankOnly ? "按 AGENT.md 双层答案规范写齐 `memorization_answer` 口述速答 + `answer` 详细解析 + 追问，写入 \(count) 道实习/正职题" : mode == .docsOnly ? "按输入素材定制架构生成/对齐全景复盘文档（含脱敏 Mermaid 链路/时序图、机制深潜与速查小表，全量活跃题 100% 嵌 `> 📌 **面试呼应**` 卡片）" : "按输入素材定制架构生成全景复盘文档（含脱敏 Mermaid 链路/时序图、机制深潜与速查小表，不复刻“置身事内/事外”）+ 按 AGENT.md 双层答案规范写齐 `memorization_answer` 口述速答 + `answer` 详细解析 + 追问，写入 \(count) 道互嵌题号的实习/正职题（100% 覆盖 `📌 面试呼应`）")（动画 SVG：\(svgLine)），写前备份并运行 python3 tools/library.py validate --check-doc-coverage 验收。"
        case .incrementalUpdate:
            "执行「经历产出更新与增量同步（严禁覆盖重跑）」：扫描工作区新增素材与最新简历（优先读 data/resumes.json），复用已有文档 id 按受影响章节增量修订（清理废弃 SVG 资产）并更新 updated_at；既有题卡保原 id 与复习历史（user_edited 先列 diff 确认；若既有题缺少 `memorization_answer` 口述速答则同步按双层答案规范补齐），新增考点从 max+1 分配 id 与 display_number（同步写齐口述速答、详细解析与追问）并补入文档章节与 `> 📌 **面试呼应**` 卡片，不再讲述的旧题标 status:\"deprecated\" 绝不硬删并移除文档呼应；更新 experiences[].last_synced_at 后运行 python3 tools/library.py validate --check-doc-coverage。"
        }
        let focusLine = focus.isEmpty ? "" : "\n- 额外考察重点：\(focus)"

        return """
        请在 Way2Offer 资料库「\(root.path)」内完成「实习/正职」经历建库任务。

        请严格按以下 Skill、领域专精指南与库内规范执行（无需额外安装，直接读取文件即可）：
        - 主流程 Skill：\(skillPath)
        - 领域专精指南（\(options.domain.title)）：\(profilePath)
        - 业务与双层答案排版规范：\(agentRulePath)
        - 数据格式与 Schema：\(formatRulePath)、\(bankSchemaPath)、\(expDocsSchemaPath)

        目标实习/正职档案：
        \(expSummary)

        本次执行参数：
        - 执行阶段：\(options.stage.title)
        - 目标题量：\(count) 题
        - 题型配比（\(options.focusMix.title)）：\(options.focusMix.guidance)
        - 脱敏红线：\(confNote)
        - 简历对齐检查：\(resumeLine)
        - 具体任务：\(stageGoal)\(focusLine)
        """
    }

    func copyExperienceBootstrapPrompt(
        experienceID: String? = nil,
        mode: InterviewProjectBootstrapMode = .docsAndBank,
        options: InterviewExperienceBootstrapOptions = .init()
    ) {
        if let root { _ = InterviewLibrary.syncMissingAgentTemplates(in: root) }
        guard let text = experienceBootstrapPrompt(experienceID: experienceID, mode: mode, options: options) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = "已复制「实习/正职 · \(options.domain.title) · \(options.stage.title)」指令，可直接粘贴给外部 Coding Agent。"
    }
}
