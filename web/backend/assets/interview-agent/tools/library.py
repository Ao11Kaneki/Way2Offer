#!/usr/bin/env python3
"""Way2Offer runtime library: search, validated import and finalize. No app build or export."""
import argparse
import copy
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile
import unicodedata

ROOT = Path(__file__).resolve().parents[1]
BANK = ROOT / "data/bank.json"
SECTIONS = {"实习/正职", "项目", "八股", "算法"}
EXPERIENCE_KINDS = {"internship", "full_time"}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as file:
        json.dump(value, file, ensure_ascii=False, indent=2)
        file.write("\n")
        temporary = Path(file.name)
    try:
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def prune_backups(folder, keep=30):
    if keep <= 0 or not folder.exists():
        return
    backups = sorted(
        (p for p in folder.iterdir() if p.is_file() and p.suffix == ".json"),
        key=lambda p: (p.stat().st_mtime, p.name),
        reverse=True,
    )
    for obsolete in backups[keep:]:
        obsolete.unlink(missing_ok=True)


def norm(value):
    return re.sub(r"[\W_]+", "", unicodedata.normalize("NFKC", value).lower())


def topic_catalog(bank):
    catalog = bank["topic_catalog"] if "topic_catalog" in bank else read(ROOT / "topics.json")
    if not isinstance(catalog, dict):
        raise ValueError("topic_catalog 必须是大类到技术主题数组的目录")
    def valid_name(name):
        return isinstance(name, str) and bool(name) and name == name.strip() and not any(c in "/\\" or unicodedata.category(c) == "Cc" for c in name)
    families = [name.lower() for name in catalog if isinstance(name, str)]
    if len(families) != len(catalog) or len(set(families)) != len(families) or any(not valid_name(name) or name == "其他" for name in catalog):
        raise ValueError("八股大类名称为空、重复或无效")
    subjects = set()
    for family, values in catalog.items():
        if not isinstance(values, list):
            raise ValueError("技术主题必须是字符串数组")
        for value in values:
            if not valid_name(value) or value.lower() in subjects or (value.lower() in families and value.lower() != family.lower()):
                raise ValueError("技术主题为空、重复、无效或与其他大类重名")
            subjects.add(value.lower())
    return {topic for values in catalog.values() for topic in values}


def validate_topic(question, catalog):
    if question.get("section") != "八股":
        return
    topic = question.get("topic")
    if topic is None:  # Old cards without a topic remain readable; complete() requires it on edits.
        return
    if not isinstance(topic, str) or topic.split("/", 1)[0].strip() not in catalog:
        raise ValueError(question.get("id", "新题") + "：八股 topic 必须使用 bank.json topic_catalog（未设置时用 topics.json）的技术主题，可用 / 追加细分；不得使用项目章节名")


def validate(bank):
    if not isinstance(bank, dict) or not isinstance(bank.get("questions"), list) or not isinstance(bank.get("projects"), list):
        raise ValueError("题库需要 projects 和 questions 数组")
    catalog = topic_catalog(bank)
    projects, experiences, ids, prefixes = set(), set(), set(), set()
    reserved_prefixes = {"BG", "ALG", "CT", "PI"}
    entity_numbers = {"interview_rank": set(), "display_number": set()}
    for p in bank["projects"]:
        if not isinstance(p, dict) or not p.get("id") or not p.get("name") or p["id"] in projects:
            raise ValueError("项目 id/name 为空或重复")
        if "prefix" in p and p["prefix"] is not None:
            if not isinstance(p["prefix"], str) or not re.fullmatch(r"[A-Z][A-Z0-9]*", p["prefix"]):
                raise ValueError("项目 " + str(p["id"]) + " 的 prefix 必须以大写字母开头，仅含大写字母和数字")
            if p["prefix"] in reserved_prefixes or p["prefix"] in prefixes:
                raise ValueError("项目 " + str(p["id"]) + " 的 prefix 与保留前缀或已有前缀冲突：" + p["prefix"])
            prefixes.add(p["prefix"])
        projects.add(p["id"])
    if "experiences" in bank:
        if not isinstance(bank["experiences"], list):
            raise ValueError("experiences 必须是实习/正职对象数组")
        for exp in bank["experiences"]:
            if not isinstance(exp, dict) or not exp.get("id") or not exp.get("name") or exp["id"] in experiences or exp["id"] in projects:
                raise ValueError("实习/正职 id/name 为空或重复")
            if exp.get("kind") is not None and exp.get("kind") not in EXPERIENCE_KINDS:
                raise ValueError("实习/正职 " + str(exp["id"]) + " 的 kind 必须是 internship 或 full_time")
            if "prefix" in exp and exp["prefix"] is not None:
                if not isinstance(exp["prefix"], str) or not re.fullmatch(r"[A-Z][A-Z0-9]*", exp["prefix"]):
                    raise ValueError("实习/正职 " + str(exp["id"]) + " 的 prefix 必须以大写字母开头，仅含大写字母和数字")
                if exp["prefix"] in reserved_prefixes or exp["prefix"] in prefixes:
                    raise ValueError("实习/正职 " + str(exp["id"]) + " 的 prefix 与保留前缀或已有前缀冲突：" + exp["prefix"])
                prefixes.add(exp["prefix"])
            experiences.add(exp["id"])
    for q in bank["questions"]:
        if not isinstance(q, dict) or not isinstance(q.get("id"), str) or not q["id"] or q["id"] in ids:
            raise ValueError("题号为空或重复")
        ids.add(q["id"])
        if not isinstance(q.get("title"), str) or not q["title"] or q.get("section") not in SECTIONS or (not isinstance(q.get("answer"), str) and q["section"] != "算法"):
            raise ValueError(q["id"] + "：题干、分区或 answer 格式错误")
        if q["section"] == "算法":
            if q.get("seen_in") or q.get("archived_seen_in") or q.get("frequency_reset_at"):
                raise ValueError(q["id"] + "：算法题不再累计面经次数，禁止包含 seen_in / archived_seen_in / frequency_reset_at")
            if "algorithm_set" in q or "solutions" in q or "codetop_rank" in q:
                complete_algorithm(q)
        if q["section"] == "项目" and q.get("project_id") not in projects:
            raise ValueError(q["id"] + "：项目未注册")
        if q["section"] == "实习/正职" and q.get("experience_id") not in experiences:
            raise ValueError(q["id"] + "：实习/正职经历未注册")
        for field, used in entity_numbers.items():
            if field not in q:
                continue
            rank = q[field]
            valid_rank = type(rank) in (int, float) and 1 <= rank <= 2147483647 and rank == int(rank)
            scoped = q["section"] in ("项目", "实习/正职")
            entity_id = q.get("experience_id") if q["section"] == "实习/正职" else q.get("project_id")
            identity = (q["section"], entity_id, int(rank)) if valid_rank else None
            if not scoped or not valid_rank or identity in used or (field == "display_number" and "-" not in q["id"]):
                raise ValueError(q["id"] + "：" + field + " 必须是所属项目/经历内唯一的正整数（不超过2147483647），题号须包含前缀")
            used.add(identity)
        if "frequency_reset_at" in q and not isinstance(q["frequency_reset_at"], str):
            raise ValueError(q["id"] + "：frequency_reset_at 必须是字符串")
        validate_topic(q, catalog)
        if "memorization_answer" in q and not isinstance(q["memorization_answer"], str):
            raise ValueError(q["id"] + "：memorization_answer 必须是字符串")
        if "answer_optimized" in q and not isinstance(q["answer_optimized"], bool):
            raise ValueError(q["id"] + "：answer_optimized 必须是布尔值")
        if "answer_optimized_at" in q and not isinstance(q["answer_optimized_at"], str):
            raise ValueError(q["id"] + "：answer_optimized_at 必须是字符串")
        if "status" in q and q["status"] not in ("active", "deprecated"):
            raise ValueError(q["id"] + "：status 只能是 active 或 deprecated")
        if "user_edited" in q and not isinstance(q["user_edited"], bool):
            raise ValueError(q["id"] + "：user_edited 必须是布尔值")
        for field in ("key_points", "boundaries", "aliases", "related_ids", "seen_in", "archived_seen_in", "personal_seen_in", "linked_project_ids", "linked_experience_ids"):
            if field in q and (not isinstance(q[field], list) or any(not isinstance(v, str) for v in q[field])):
                raise ValueError(q["id"] + "：" + field + " 必须是字符串数组")
        if "followups" in q and (not isinstance(q["followups"], list) or any(not isinstance(v, str) and not (isinstance(v, dict) and isinstance(v.get("q"), str) and v["q"] and isinstance(v.get("a"), str) and v["a"]) for v in q["followups"])):
            raise ValueError(q["id"] + "：followups 格式错误")
    if "memorization_bank_ids" in bank:
        selected = bank["memorization_bank_ids"]
        if not isinstance(selected, list) or any(not isinstance(i, str) or i not in ids for i in selected) or len(set(selected)) != len(selected):
            raise ValueError("memorization_bank_ids 必须是不重复且存在的题号数组，由用户在软件内维护")
    if "personal_interviews" in bank:
        if not isinstance(bank["personal_interviews"], list):
            raise ValueError("personal_interviews 必须是数组")
        for pi in bank["personal_interviews"]:
            if not isinstance(pi, dict):
                raise ValueError("personal_interviews 条目必须是对象")
            status = pi.get("project_review_status")
            if status is not None and status not in ("pending", "confirmed"):
                raise ValueError("personal_interviews.project_review_status 只能为 pending 或 confirmed")
            if "items" in pi:
                if not isinstance(pi["items"], list):
                    raise ValueError("personal_interviews.items 必须是数组")
                for entry in pi["items"]:
                    if not isinstance(entry, dict):
                        raise ValueError("personal_interviews.items 条目必须是对象")
                    for list_key in ("linked_question_ids", "project_ids", "experience_ids"):
                        if list_key in entry and (not isinstance(entry[list_key], list) or any(not isinstance(v, str) for v in entry[list_key])):
                            raise ValueError("personal_interviews.items." + list_key + " 必须是字符串数组")
    return bank


def validate_project_docs(bank, root=None):
    base_root = Path(root) if root is not None else ROOT
    registry_path = base_root / "data/project-docs.json"
    if not registry_path.exists():
        return 0
    registry = read(registry_path)
    if not isinstance(registry, dict) or not isinstance(registry.get("documents"), list):
        raise ValueError("data/project-docs.json 必须是包含 documents 数组的对象，请参考 schemas/project-docs.schema.json")
    if "schema_version" in registry and registry["schema_version"] != 1:
        raise ValueError("data/project-docs.json 的 schema_version 必须为 1")
    if "link_questions" in registry and not isinstance(registry["link_questions"], bool):
        raise ValueError("data/project-docs.json 的 link_questions 必须是布尔值")
    project_ids = {p["id"] for p in bank.get("projects", []) if isinstance(p, dict) and p.get("id")}
    storage_dir = (base_root / "项目文档").resolve()
    seen_ids = set()
    for doc in registry["documents"]:
        if not isinstance(doc, dict):
            raise ValueError("data/project-docs.json 的 documents 条目必须是对象")
        for field in ("id", "project_id", "title", "mode", "added_at"):
            if not isinstance(doc.get(field), str) or not doc[field].strip():
                raise ValueError("data/project-docs.json 文档缺少必填字符串字段：" + field)
        doc_id = doc["id"]
        if doc_id in seen_ids:
            raise ValueError("data/project-docs.json 文档 id 重复：" + doc_id)
        seen_ids.add(doc_id)
        if doc["project_id"] not in project_ids:
            raise ValueError("data/project-docs.json 文档 " + doc_id + " 的 project_id 未在 bank.json projects 中注册：" + doc["project_id"])
        mode = doc["mode"]
        if mode == "linked":
            src = doc.get("source_path")
            if not isinstance(src, str) or not src.strip() or not Path(src).is_absolute():
                raise ValueError("data/project-docs.json 文档 " + doc_id + "（linked）必须提供绝对路径 source_path")
        elif mode == "copied":
            stored = doc.get("stored_file")
            if not isinstance(stored, str) or not stored.strip():
                raise ValueError("data/project-docs.json 文档 " + doc_id + "（copied）必须提供 stored_file")
            if stored.startswith("项目文档/") or stored.startswith("/") or "\\" in stored or ".." in Path(stored).parts:
                raise ValueError("data/project-docs.json 文档 " + doc_id + " 的 stored_file 必须是相对于 项目文档/ 的安全路径，严禁重复加 项目文档/ 前缀：" + stored)
            resolved = (storage_dir / stored).resolve()
            if not resolved.is_relative_to(storage_dir) or not resolved.is_file():
                raise ValueError("data/project-docs.json 文档 " + doc_id + " 对应的本地副本不存在：" + str(storage_dir / stored))
        else:
            raise ValueError("data/project-docs.json 文档 " + doc_id + " 的 mode 必须为 linked 或 copied")
    return len(registry["documents"])


def validate_experience_docs(bank, root=None):
    base_root = Path(root) if root is not None else ROOT
    registry_path = base_root / "data/experience-docs.json"
    if not registry_path.exists():
        return 0
    registry = read(registry_path)
    if not isinstance(registry, dict) or not isinstance(registry.get("documents"), list):
        raise ValueError("data/experience-docs.json 必须是包含 documents 数组的对象，请参考 schemas/experience-docs.schema.json")
    if "schema_version" in registry and registry["schema_version"] != 1:
        raise ValueError("data/experience-docs.json 的 schema_version 必须为 1")
    if "link_questions" in registry and not isinstance(registry["link_questions"], bool):
        raise ValueError("data/experience-docs.json 的 link_questions 必须是布尔值")
    experience_ids = {e["id"] for e in bank.get("experiences", []) if isinstance(e, dict) and e.get("id")}
    storage_dir = (base_root / "实习正职文档").resolve()
    seen_ids = set()
    for doc in registry["documents"]:
        if not isinstance(doc, dict):
            raise ValueError("data/experience-docs.json 的 documents 条目必须是对象")
        for field in ("id", "experience_id", "title", "mode", "added_at"):
            if not isinstance(doc.get(field), str) or not doc[field].strip():
                raise ValueError("data/experience-docs.json 文档缺少必填字符串字段：" + field)
        doc_id = doc["id"]
        if doc_id in seen_ids:
            raise ValueError("data/experience-docs.json 文档 id 重复：" + doc_id)
        seen_ids.add(doc_id)
        if doc["experience_id"] not in experience_ids:
            raise ValueError("data/experience-docs.json 文档 " + doc_id + " 的 experience_id 未在 bank.json experiences 中注册：" + doc["experience_id"])
        mode = doc["mode"]
        if mode == "linked":
            src = doc.get("source_path")
            if not isinstance(src, str) or not src.strip() or not Path(src).is_absolute():
                raise ValueError("data/experience-docs.json 文档 " + doc_id + "（linked）必须提供绝对路径 source_path")
        elif mode == "copied":
            stored = doc.get("stored_file")
            if not isinstance(stored, str) or not stored.strip():
                raise ValueError("data/experience-docs.json 文档 " + doc_id + "（copied）必须提供 stored_file")
            if stored.startswith("实习正职文档/") or stored.startswith("/") or "\\" in stored or ".." in Path(stored).parts:
                raise ValueError("data/experience-docs.json 文档 " + doc_id + " 的 stored_file 必须是相对于 实习正职文档/ 的安全路径，严禁重复加前缀：" + stored)
            resolved = (storage_dir / stored).resolve()
            if not resolved.is_relative_to(storage_dir) or not resolved.is_file():
                raise ValueError("data/experience-docs.json 文档 " + doc_id + " 对应的本地副本不存在：" + str(storage_dir / stored))
        else:
            raise ValueError("data/experience-docs.json 文档 " + doc_id + " 的 mode 必须为 linked 或 copied")
    return len(registry["documents"])


def display_question_id(question):
    if "display_number" in question and question["display_number"] is not None:
        return question["id"].rsplit("-", 1)[0] + f"-{int(question['display_number']):03d}"
    return question["id"]


def _extract_doc_question_refs(text):
    refs = set()
    in_fence = False
    general_section_level = None
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        heading = re.match(r"^(#{1,6})\s+(.+)$", stripped)
        if heading:
            level = len(heading.group(1))
            if "通用问题" in heading.group(2):
                general_section_level = level
            elif general_section_level is not None and level <= general_section_level:
                general_section_level = None
            continue
        if "面试呼应" in line or general_section_level is not None:
            refs.update(re.findall(r"\b[A-Z][A-Z0-9]*-\d+\b", line))
    return refs


def _doc_coverage_issues(bank, registry_rel, storage_name, entity_key, id_key, section, label, root=None):
    base_root = Path(root) if root is not None else ROOT
    registry_path = base_root / registry_rel
    if not registry_path.exists():
        return []
    registry = read(registry_path)
    storage_dir = (base_root / storage_name).resolve()
    docs_by_entity = {}
    for doc in registry.get("documents", []):
        if not isinstance(doc, dict) or not doc.get(id_key):
            continue
        fp = (storage_dir / doc["stored_file"]).resolve() if doc.get("mode") == "copied" and doc.get("stored_file") else (Path(doc["source_path"]) if doc.get("mode") == "linked" and doc.get("source_path") else None)
        if fp is not None and fp.is_file():
            docs_by_entity.setdefault(doc[id_key], []).append(fp)
    names = {e["id"]: e.get("name", e["id"]) for e in bank.get(entity_key, []) if isinstance(e, dict) and e.get("id")}
    issues = []
    for entity_id, files in docs_by_entity.items():
        scoped = [q for q in bank.get("questions", []) if q.get("section") == section and q.get(id_key) == entity_id]
        if not scoped:
            continue
        refs = set()
        for fp in files:
            refs.update(_extract_doc_question_refs(fp.read_text(encoding="utf-8", errors="ignore")))
        active = sorted([q for q in scoped if str(q.get("status", "")).lower() != "deprecated"], key=lambda q: (q.get("display_number") or 10**9, q["id"]))
        deprecated = sorted([q for q in scoped if str(q.get("status", "")).lower() == "deprecated"], key=lambda q: (q.get("display_number") or 10**9, q["id"]))
        missing = [display_question_id(q) for q in active if display_question_id(q) not in refs]
        stale = [display_question_id(q) for q in deprecated if display_question_id(q) in refs]
        title = names.get(entity_id, entity_id)
        if missing:
            issues.append(f"{label}「{title}」文档缺少 {len(missing)} 道活跃题的题号引用（面试呼应/通用问题清单）：{', '.join(missing)}")
        if stale:
            issues.append(f"{label}「{title}」文档仍引用了已废弃题号：{', '.join(stale)}")
    return issues


def check_all_doc_coverage(bank, root=None):
    return (
        _doc_coverage_issues(bank, "data/project-docs.json", "项目文档", "projects", "project_id", "项目", "项目", root)
        + _doc_coverage_issues(bank, "data/experience-docs.json", "实习正职文档", "experiences", "experience_id", "实习/正职", "实习/正职", root)
    )


def complete_algorithm(question):
    require_text(question.get("topic"), "算法分类 topic")
    if "algorithm_set" in question:
        require_text(question["algorithm_set"], "题单 algorithm_set")
        if len(question["algorithm_set"].strip()) > 80:
            raise ValueError("题单名称最多 80 字")
    if "codetop_rank" in question:
        rank = question["codetop_rank"]
        if type(rank) not in (int, float) or rank < 1 or rank != int(rank):
            raise ValueError("codetop_rank 必须是正整数")
    if "solutions" in question:
        sols = question["solutions"]
        if not isinstance(sols, list) or any(
            not isinstance(s, dict) or not isinstance(s.get("name"), str) or not s["name"].strip()
            or ("code" in s and not isinstance(s["code"], str))
            or ("note" in s and not isinstance(s["note"], str))
            for s in sols
        ):
            raise ValueError("solutions 必须是解法数组，每条需包含非空方法名 name")


def complete(question, require_summary=False, catalog=None):
    if question.get("section") == "算法":
        require_text(question.get("title"), "算法题标题")
        complete_algorithm(question)
        return
    for field in ("title", "topic", "answer"):
        if not isinstance(question.get(field), str) or not question[field].strip():
            raise ValueError("新题或修订题必须补齐 " + field)
    validate_topic(question, catalog if catalog is not None else topic_catalog(read(BANK)))
    for field in ("key_points", "boundaries"):
        if field in question and (not isinstance(question[field], list) or any(not isinstance(x, str) for x in question[field])):
            raise ValueError(field + " 必须是字符串数组")
    followups = question.get("followups", [])
    if followups is None:
        followups = []
    if not isinstance(followups, list):
        raise ValueError("followups 必须是追问数组")
    valid_followup = lambda f: isinstance(f, dict) and all(isinstance(f.get(k), str) and f[k].strip() for k in ("q", "a"))
    if question.get("section") in ("项目", "实习/正职"):
        if len(followups) < 2 or any(not valid_followup(f) for f in followups):
            raise ValueError("项目与实习/正职题至少需要两条 q/a 追问")
    elif question.get("section") == "八股":
        if any(not valid_followup(f) for f in followups):
            raise ValueError("八股题追问每条都必须包含非空 q 与 a")
    elif followups:
        raise ValueError("该题型不要配置追问")
    if "memorization_answer" in question and not isinstance(question["memorization_answer"], str):
        raise ValueError("memorization_answer 必须是字符串")


def digest(value):
    return hashlib.sha256(value).hexdigest()


def question_digest(question):
    return digest(json.dumps(question, ensure_ascii=False, sort_keys=True).encode("utf-8"))


def require_text(value, label):
    if not isinstance(value, str) or not value.strip():
        raise ValueError(label + " 必须为非空字符串")


def check_coverage(coverage, count, raw):
    if not isinstance(coverage, list) or not coverage:
        raise ValueError("导入包必须有逐题 coverage 原文覆盖清单")
    covered = set()
    for entry in coverage:
        if not isinstance(entry, dict):
            raise ValueError("coverage 条目必须是对象")
        require_text(entry.get("text"), "coverage.text")
        if " ".join(entry["text"].split()) not in " ".join(raw.split()):
            raise ValueError("coverage.text 必须是原文片段，不得用摘要代替")
        indexes = entry.get("question_indexes")
        if not isinstance(indexes, list) or any(type(i) is not int or i < 0 or i >= count for i in indexes):
            raise ValueError("coverage.question_indexes 必须引用导入包 questions 的有效位置")
        if len(set(indexes)) != len(indexes):
            raise ValueError("coverage.question_indexes 不得重复")
        if len(indexes) != 1:
            require_text(entry.get("reason"), "拆题或待处理项的 coverage.reason")
        covered.update(indexes)
    if covered != set(range(count)):
        raise ValueError("每道导入题都必须能回溯到 coverage 原文清单")


def check_review(review, decision, question_id, known_ids):
    if not isinstance(review, dict):
        raise ValueError("每道导入题必须有 review 审查记录，先使用 way2offer-import Skill")
    keywords = review.get("search_keywords")
    if not isinstance(keywords, list) or any(not isinstance(k, str) or not k.strip() for k in keywords) or len({k.strip().casefold() for k in keywords}) < 3:
        raise ValueError("review.search_keywords 必须记录至少 3 组实际检索的不同关键词")
    candidates = review.get("candidate_ids")
    if not isinstance(candidates, list) or any(not isinstance(i, str) or i not in known_ids for i in candidates):
        raise ValueError("review.candidate_ids 必须引用检索到的有效旧题号")
    if review.get("decision") != decision or (decision == "match" and question_id not in candidates):
        raise ValueError("review 决策与实际匹配不符，匹配旧题须列入 candidate_ids")
    for key in ("reason", "topic_reason"):
        require_text(review.get(key), "review." + key)
    if review.get("status") not in ("verified", "pending"):
        raise ValueError("review.status 必须为 verified 或 pending")
    if not isinstance(review.get("evidence"), list):
        raise ValueError("review.evidence 必须为数组；非项目核验可为空")


def check_project_evidence(question, review, projects):
    if review["status"] == "pending":
        return
    source = projects[question["project_id"]].get("source_root")
    if not isinstance(source, str) or not Path(source).is_absolute() or not Path(source).is_dir():
        raise ValueError(question["id"] + "：项目 source_root 不可核验，请标 pending 并说明事实边界")
    if not review["evidence"]:
        raise ValueError(question["id"] + "：项目新题或修订必须记录源码证据")
    for evidence in review["evidence"]:
        if not isinstance(evidence, dict):
            raise ValueError("源码证据必须是包含 path/symbol/sha256/note 的对象")
        for field in ("path", "symbol", "sha256", "note"):
            require_text(evidence.get(field), "evidence." + field)
        path = Path(evidence["path"])
        if not path.is_absolute() or not path.resolve().is_relative_to(Path(source).resolve()) or not path.is_file():
            raise ValueError("源码证据必须位于项目 source_root 内且文件存在：" + str(path))
        if digest(path.read_bytes()) != evidence["sha256"]:
            raise ValueError("源码证据已变化，重新核验并更新 sha256：" + str(path))


def check_import_reviews(change, bank):
    lookup = {q["id"]: q for q in bank["questions"]}
    projects = {p["id"]: p for p in bank["projects"]}
    reviewed = set()
    for reference in change.get("import_reviews", {}).values():
        path = ROOT / reference["path"]
        if not path.resolve().is_relative_to((ROOT / "面经/导入记录").resolve()) or digest(path.read_bytes()) != reference["sha256"]:
            raise ValueError("导入审查记录缺失或被修改，请重新预览导入")
        record = read(path)
        if record.get("source", {}).get("is_personal") and isinstance(record.get("personal_items"), list):
            if not record["personal_items"]:
                raise ValueError(record["source"]["name"] + "：个人面经题目列表为空，不能 finalize")
            for pitem in record["personal_items"]:
                linked = list(pitem.get("linked_question_ids") or [])
                if pitem.get("question_id") and pitem["question_id"] not in linked:
                    linked.append(pitem["question_id"])
                for qid in linked:
                    if qid not in lookup:
                        raise ValueError(qid + "：个人面经关联题号不存在")
            for qid in record.get("question_ids", []):
                reviewed.add(qid)
            continue
        check_coverage(record["coverage"], len(record["reviews"]), record["source"]["raw_text"])
        if any(not e["question_indexes"] for e in record["coverage"]):
            raise ValueError(record["source"]["name"] + "：仍有原问题待处理，不能 finalize")
        for item in record["reviews"]:
            question_id, review = item["question_id"], item["review"]
            if question_id not in lookup:
                raise ValueError(question_id + "：待审题号不存在")
            if review["status"] != "verified":
                raise ValueError(question_id + "：审查状态仍为 pending，不能 finalize")
            if item["requires_project_evidence"]:
                check_project_evidence(lookup[question_id], review, projects)
            reviewed.add(question_id)
    for question_id, expected in change.get("question_hashes", {}).items():
        if question_id not in lookup or question_id not in reviewed or question_digest(lookup[question_id]) != expected:
            raise ValueError(question_id + "：入库内容变化或审查记录未覆盖，请重新预览导入")


def normalize_scope_ids(raw, flag_name):
    if raw is None:
        return []
    entries = [raw] if isinstance(raw, str) else list(raw)
    result = []
    for entry in entries:
        if not isinstance(entry, str):
            raise ValueError(f"{flag_name} 必须指定已登记的 id")
        parts = [part.strip() for part in entry.split(",")]
        if not parts or any(not part for part in parts):
            raise ValueError(f"{flag_name} 必须指定已登记的 id")
        for part in parts:
            if part not in result:
                result.append(part)
    return result


def reconcile_personal_seen_in(bank, source_name, linked_ids, previous_linked_ids=None):
    source_name = str(source_name or "").strip()
    if not source_name:
        return
    still_linked_by_others = set()
    for iv in bank.get("personal_interviews", []):
        if not isinstance(iv, dict) or iv.get("source_name") != source_name:
            continue
        for entry in iv.get("items", []):
            if not isinstance(entry, dict):
                continue
            for qid in entry.get("linked_question_ids") or []:
                if isinstance(qid, str) and qid:
                    still_linked_by_others.add(qid)
            qid = entry.get("question_id")
            if isinstance(qid, str) and qid:
                still_linked_by_others.add(qid)
    active_ids = set(linked_ids) | still_linked_by_others
    for q in bank.get("questions", []):
        if q.get("section") == "算法":
            for field in ("seen_in", "archived_seen_in", "frequency_reset_at", "method_summary", "personal_seen_in"):
                q.pop(field, None)
            continue
        qid = q["id"]
        p_seen = list(q.get("personal_seen_in") or [])
        had_personal = source_name in p_seen
        if qid in active_ids:
            q["personal_seen_in"] = list(dict.fromkeys([*p_seen, source_name]))
            q["seen_in"] = list(dict.fromkeys([*(q.get("seen_in") or []), source_name]))
        elif had_personal:
            next_p = [s for s in p_seen if s != source_name]
            if next_p:
                q["personal_seen_in"] = next_p
            else:
                q.pop("personal_seen_in", None)
            q["seen_in"] = [s for s in (q.get("seen_in") or []) if s != source_name]


def import_personal_packet(
    original, bank, packet_bytes, packet, source, name, raw,
    dry_run, preview_token, project_interviews, experience_interviews,
    project_ids, experience_ids,
):
    project_interview_set = set(project_interviews)
    experience_interview_set = set(experience_interviews)
    raw_items = packet.get("items")
    lookup = {q["id"]: q for q in bank["questions"]}
    if raw_items is None:
        legacy_qs = packet.get("questions") or []
        legacy_cov = packet.get("coverage") or []
        if not isinstance(legacy_qs, list) or not legacy_qs:
            raise ValueError("个人面经导入包需要非空 items 数组（所有提取问题单独保留，仅关联知识库已有题）")
        for item in legacy_qs:
            if not isinstance(item, dict) or not item.get("id") or item["id"] not in lookup:
                raise ValueError("个人面经采用独立保留 + 仅关联知识库已有题模式，禁止新建题库题；请使用 items[] 并仅关联已有题号")
            if any(k in item for k in ("answer", "memorization_answer", "key_points", "boundaries", "followups", "solutions")):
                raise ValueError("个人面经仅做关联知识库已有题并累计个人面经次数，禁止在个人面经导入中改写题库答案")
        raw_items = []
        if isinstance(legacy_cov, list) and legacy_cov:
            for idx, cov in enumerate(legacy_cov):
                if not isinstance(cov, dict) or not str(cov.get("text") or "").strip():
                    continue
                qids = [legacy_qs[i]["id"] for i in (cov.get("question_indexes") or []) if isinstance(i, int) and 0 <= i < len(legacy_qs)]
                raw_items.append({"id": f"item-{idx + 1}", "raw_question": str(cov["text"]).strip(), "linked_question_ids": qids, "note": str(cov.get("reason") or "").strip()})
        else:
            for idx, lq in enumerate(legacy_qs):
                raw_items.append({"id": f"item-{idx + 1}", "raw_question": str(lq.get("title") or lookup[lq["id"]]["title"]).strip(), "linked_question_ids": [lq["id"]]})
    if not isinstance(raw_items, list) or not raw_items:
        raise ValueError("个人面经导入包需要非空 items 数组")
    if packet.get("questions"):
        for item in packet["questions"]:
            if not isinstance(item, dict) or not item.get("id") or item["id"] not in lookup:
                raise ValueError("个人面经采用独立保留 + 仅关联知识库已有题模式，禁止新建题库题")
    review_status = str(source.get("project_review_status") or "confirmed").strip()
    if review_status not in ("pending", "confirmed"):
        raise ValueError("source.project_review_status 只能为 pending 或 confirmed")
    normalized_items = []
    all_linked_ids = []
    all_item_projects = list(project_interviews)
    all_item_experiences = list(experience_interviews)
    for idx, entry in enumerate(raw_items):
        if not isinstance(entry, dict):
            raise ValueError("items 条目必须是对象")
        rq = str(entry.get("raw_question") or entry.get("question") or "").strip()
        if not rq:
            raise ValueError(f"items[{idx}] 缺少 raw_question 原问题文本")
        item_pids = []
        for pid in (entry.get("project_ids") or []):
            if not isinstance(pid, str) or pid not in project_ids:
                raise ValueError(f"items[{idx}] 包含未登记的项目 id：{pid}")
            if pid not in item_pids:
                item_pids.append(pid)
        item_eids = []
        for eid in (entry.get("experience_ids") or []):
            if not isinstance(eid, str) or eid not in experience_ids:
                raise ValueError(f"items[{idx}] 包含未登记的实习/正职 id：{eid}")
            if eid not in item_eids:
                item_eids.append(eid)
        linked = []
        raw_linked = entry.get("linked_question_ids")
        if raw_linked is not None:
            if not isinstance(raw_linked, list):
                raise ValueError(f"items[{idx}].linked_question_ids 必须是字符串数组")
            for qid in raw_linked:
                if isinstance(qid, str) and qid.strip() and qid.strip() not in linked:
                    linked.append(qid.strip())
        single_qid = str(entry.get("question_id") or "").strip()
        if single_qid and single_qid not in linked:
            linked.insert(0, single_qid)
        for qid in linked:
            if qid not in lookup:
                raise ValueError(f"items[{idx}] 关联了不存在的知识库题号：{qid}（个人面经只能关联已有题）")
            q = lookup[qid]
            if q.get("section") == "项目":
                qpid = q.get("project_id")
                if qpid not in item_pids and qpid not in project_interview_set:
                    raise ValueError(f"关联项目题 {qid} 前，须先由用户在对应题目的 project_ids 中标记项目 {qpid}（或传 --project-interview {qpid}）")
                if qpid and qpid not in item_pids:
                    item_pids.append(qpid)
            elif q.get("section") == "实习/正职":
                qeid = q.get("experience_id")
                if qeid not in item_eids and qeid not in experience_interview_set:
                    raise ValueError(f"关联实习/正职题 {qid} 前，须先由用户在对应题目的 experience_ids 中标记经历 {qeid}（或传 --experience-interview {qeid}）")
                if qeid and qeid not in item_eids:
                    item_eids.append(qeid)
            if qid not in all_linked_ids:
                all_linked_ids.append(qid)
        for pid in item_pids:
            if pid not in all_item_projects:
                all_item_projects.append(pid)
        for eid in item_eids:
            if eid not in all_item_experiences:
                all_item_experiences.append(eid)
        item_out = {
            "id": str(entry.get("id") or f"item-{idx + 1}").strip() or f"item-{idx + 1}",
            "raw_question": rq,
            "question_id": linked[0] if linked else "",
        }
        if linked:
            item_out["linked_question_ids"] = linked
        if item_pids:
            item_out["project_ids"] = item_pids
        if item_eids:
            item_out["experience_ids"] = item_eids
        note = str(entry.get("note") or "").strip()
        if note:
            item_out["note"] = note
        normalized_items.append(item_out)
    source = {
        **source,
        "is_personal": True,
        "project_review_status": review_status,
        **({"project_interview_id": all_item_projects[0]} if len(all_item_projects) == 1 else {}),
        **({"project_interview_ids": all_item_projects} if all_item_projects else {}),
        **({"experience_interview_id": all_item_experiences[0]} if len(all_item_experiences) == 1 else {}),
        **({"experience_interview_ids": all_item_experiences} if all_item_experiences else {}),
    }
    scope = (
        (b"\x00proj:" + ",".join(sorted(project_interviews)).encode("utf-8") if project_interviews else b"")
        + (b"\x00exp:" + ",".join(sorted(experience_interviews)).encode("utf-8") if experience_interviews else b"")
        + b"\x00personal"
    )
    token = digest(original + b"\x00" + packet_bytes + scope)
    if not dry_run and preview_token != token:
        raise ValueError("缺少有效 preview_token 或预览后题库/导入包已变化，请重新执行 import --dry-run")
    interviews = bank.setdefault("personal_interviews", [])
    existing_idx = next((i for i, iv in enumerate(interviews) if isinstance(iv, dict) and iv.get("source_name") == name), None)
    now_stamp = dt.datetime.now().strftime("%Y-%m-%d-%H%M%S")
    iv_entry = dict(interviews[existing_idx]) if existing_idx is not None else {
        "id": f"PI-{now_stamp}",
        "source_name": name,
        "created_at": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
    }
    iv_entry["company"] = str(source.get("company") or "").strip()
    iv_entry["role"] = str(source.get("role") or "").strip()
    iv_entry["round"] = str(source.get("round") or "").strip()
    iv_entry["date"] = str(source.get("interview_date") or source.get("date") or "").strip()
    iv_entry["result"] = str(source.get("result") or "待结果").strip() or "待结果"
    iv_entry["project_ids"] = all_item_projects
    iv_entry["experience_ids"] = all_item_experiences
    iv_entry["project_review_status"] = review_status
    iv_entry["notes"] = str(source.get("notes") or "").strip()
    iv_entry["raw_text"] = raw
    iv_entry["items"] = normalized_items
    if existing_idx is not None:
        interviews[existing_idx] = iv_entry
    else:
        interviews.append(iv_entry)
    reconcile_personal_seen_in(bank, name, all_linked_ids)
    validate(bank)
    print(f"个人面经保留：{len(normalized_items)} 题；关联知识库题号：{', '.join(all_linked_ids) or '无'}（不新建题库题）")
    safe = re.sub(r'[/\\:\x00-\x1f]', '-', name)[:120]
    source_path = ROOT / "面经/原文" / (safe + ".md")
    pending_path = ROOT / "data/.export-pending.json"
    previous = read(pending_path) if pending_path.exists() else {}
    in_pending = name in (previous.get("import_reviews") or {})
    if source_path.exists() and source_path.read_text(encoding="utf-8") != raw and not in_pending:
        raise ValueError("同一来源已有不同原文，请确认场次名称，未覆盖")
    if dry_run:
        print("预览通过，未写入文件。")
        print("preview_token:", token)
        return
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    if BANK.read_bytes() != original:
        raise ValueError("题库被另一进程修改，请重新读取后再导入")
    backup = ROOT / "data/backups" / ("bank-" + stamp + ".json")
    write(backup, json.loads(original))
    prune_backups(ROOT / "data/backups", keep=30)
    record_path = ROOT / "面经/导入记录" / (stamp + ".json")
    write(record_path, {"workflow_version": 2, "source": source, "new": [], "question_ids": all_linked_ids, "personal_items": normalized_items, "coverage": [], "reviews": []})
    references = {**previous.get("import_reviews", {}), name: {"path": str(record_path.relative_to(ROOT)), "sha256": digest(record_path.read_bytes())}}
    updated_lookup = {q["id"]: q for q in bank["questions"]}
    hashes = {**previous.get("question_hashes", {}), **{i: question_digest(updated_lookup[i]) for i in all_linked_ids if i in updated_lookup}}
    source_path.parent.mkdir(parents=True, exist_ok=True)
    source_path.write_text(raw, encoding="utf-8")
    write(BANK, bank)
    write(pending_path, {**previous, "at": stamp, "reason": "个人面经导入待核验", "question_ids": list(dict.fromkeys(previous.get("question_ids", []))), "import_reviews": references, "question_hashes": hashes})
    print("已导入个人面经并备份。核验完成后运行 finalize，再到软件刷新。")


def import_packet(path, dry_run, preview_token=None, project_interview=None, personal=False, experience_interview=None):
    original = BANK.read_bytes()
    bank = validate(json.loads(original))
    packet_bytes = path.read_bytes()
    packet = json.loads(packet_bytes)
    if not isinstance(packet, dict) or packet.get("workflow_version") != 2:
        raise ValueError("导入包必须使用 workflow_version: 2，先读取 way2offer-import Skill 与资料格式.md")
    source = packet.get("source", {})
    if not isinstance(source, dict):
        raise ValueError("source 必须为对象")
    name, raw = source.get("name"), source.get("raw_text")
    if not isinstance(name, str) or not name.strip() or not isinstance(raw, str) or not raw.strip():
        raise ValueError("source.name 和 source.raw_text 必须保留来源和原文")
    project_ids = {project["id"] for project in bank["projects"]}
    experience_ids = {exp["id"] for exp in bank.get("experiences", []) if isinstance(exp, dict) and exp.get("id")}
    project_interviews = normalize_scope_ids(project_interview, "--project-interview")
    experience_interviews = normalize_scope_ids(experience_interview, "--experience-interview")
    if any(pid not in project_ids for pid in project_interviews):
        raise ValueError("--project-interview 必须指定已登记的项目 id")
    if any(eid not in experience_ids for eid in experience_interviews):
        raise ValueError("--experience-interview 必须指定已登记的实习/正职 id")
    project_interview_set = set(project_interviews)
    experience_interview_set = set(experience_interviews)
    if source.get("project_interview_id") is not None:
        if not isinstance(source.get("project_interview_id"), str) or project_interviews != [source["project_interview_id"]]:
            raise ValueError("导入包声明的项目归属与 --project-interview 不一致")
    if source.get("project_interview_ids") is not None:
        declared = source.get("project_interview_ids")
        if not isinstance(declared, list) or not all(isinstance(x, str) and x.strip() for x in declared) or set(declared) != project_interview_set:
            raise ValueError("导入包声明的项目归属与 --project-interview 不一致")
    if source.get("experience_interview_id") is not None:
        if not isinstance(source.get("experience_interview_id"), str) or experience_interviews != [source["experience_interview_id"]]:
            raise ValueError("导入包声明的实习/正职归属与 --experience-interview 不一致")
    if source.get("experience_interview_ids") is not None:
        declared = source.get("experience_interview_ids")
        if not isinstance(declared, list) or not all(isinstance(x, str) and x.strip() for x in declared) or set(declared) != experience_interview_set:
            raise ValueError("导入包声明的实习/正职归属与 --experience-interview 不一致")
    is_personal = bool(personal or source.get("is_personal"))
    if is_personal:
        return import_personal_packet(
            original, bank, packet_bytes, packet, source, name, raw,
            dry_run, preview_token, project_interviews, experience_interviews,
            project_ids, experience_ids,
        )
    if not isinstance(packet.get("questions"), list) or not packet["questions"]:
        raise ValueError("导入包需要非空 questions 数组")
    check_coverage(packet.get("coverage"), len(packet["questions"]), raw)
    source = {
        **source,
        "project_interview_id": project_interviews[0] if len(project_interviews) == 1 else None,
        **({"project_interview_ids": project_interviews} if project_interviews else {}),
        **({"experience_interview_id": experience_interviews[0]} if len(experience_interviews) == 1 else {}),
        **({"experience_interview_ids": experience_interviews} if experience_interviews else {}),
    }
    scope = (
        (b"\x00proj:" + ",".join(sorted(project_interviews)).encode("utf-8") if project_interviews else b"")
        + (b"\x00exp:" + ",".join(sorted(experience_interviews)).encode("utf-8") if experience_interviews else b"")
    )
    token = digest(original + b"\x00" + packet_bytes + scope)
    if not dry_run and preview_token != token:
        raise ValueError("缺少有效 preview_token 或预览后题库/导入包已变化，请重新执行 import --dry-run")
    cfg_path = ROOT / "data/coach-config.json"
    cfg = read(cfg_path) if cfg_path.exists() else {}
    projects = {p["id"]: p for p in bank["projects"]}
    experiences = {e["id"]: e for e in bank.get("experiences", []) if isinstance(e, dict) and e.get("id")}
    known_ids = {q["id"] for q in bank["questions"]}
    pending_path = ROOT / "data/.export-pending.json"
    previous = read(pending_path) if pending_path.exists() else {}
    pending_content = set(previous.get("question_ids") or []) if previous.get("import_reviews") else set()
    changes, created, content_changes, topic_changes, summary_changes, reviews = [], [], [], [], [], []
    for item in packet["questions"]:
        if not isinstance(item, dict):
            raise ValueError("题目必须是对象")
        if item.get("id"):
            matches = [q for q in bank["questions"] if q["id"] == item["id"]]
        else:
            matches = [
                q for q in bank["questions"]
                if (q.get("project_id") if q["section"] == "项目" else None)
                == (item.get("project_id") if item.get("section") == "项目" else None)
                and (q.get("experience_id") if q["section"] == "实习/正职" else None)
                == (item.get("experience_id") if item.get("section") == "实习/正职" else None)
                and norm(item.get("title", "")) in [norm(t) for t in [q["title"], *q.get("aliases", [])]]
            ]
        if len(matches) > 1 or (item.get("id") and not matches):
            raise ValueError("题目匹配歧义或指定题号不存在，请先 search")
        target = matches[0] if matches else item
        if target.get("section") == "项目" and target.get("project_id") not in project_interview_set:
            raise ValueError("只有用户明确指定该项目的真实面经，才能新增、匹配或累计该项目题；请使用 --project-interview 项目id（多项目可重复传参）")
        if target.get("section") == "实习/正职" and target.get("experience_id") not in experience_interview_set:
            raise ValueError("只有用户明确指定该实习/正职的真实面经，才能新增、匹配或累计该经历题；请使用 --experience-interview 经历id（多经历可重复传参）")
        if matches and item.get("section") and item["section"] != target.get("section"):
            raise ValueError("匹配旧题不能改变题型")
        if matches and item.get("project_id") and item["project_id"] != target.get("project_id"):
            raise ValueError("匹配旧题不能改变项目归属")
        if matches and item.get("experience_id") and item["experience_id"] != target.get("experience_id"):
            raise ValueError("匹配旧题不能改变实习/正职归属")
        review = item.get("review")
        already_in_source = name in matches[0].get("seen_in", []) or name in matches[0].get("personal_seen_in", []) or name in (previous.get("import_reviews") or {}) if matches else False
        replay = bool(matches and not item.get("id") and isinstance(review, dict) and review.get("decision") == "new" and already_in_source)
        check_review(review, "match" if matches and not replay else "new", matches[0]["id"] if matches else None, known_ids)
        algorithm = target.get("section") == "算法"
        algorithm_fields = ("algorithm_set", "solutions")
        answer_fields = ("answer", "memorization_answer", "key_points", "boundaries", "followups", "answer_status")
        if algorithm and any(field in item for field in answer_fields):
            raise ValueError("算法题使用解题笔记，不提交常规问答字段")
        if not algorithm and any(field in item for field in algorithm_fields):
            raise ValueError("题单与解法字段仅用于算法题")
        full_change = not matches or any(field in item for field in (algorithm_fields if algorithm else ("answer", "key_points", "boundaries", "followups", "answer_status")))
        if matches:
            q = matches[0]
            updated = copy.deepcopy(q)
            for field in (*answer_fields, *algorithm_fields, "topic", "priority"):
                if field in item:
                    if field == "followups" and item.get("merge_followups") is True:
                        existing = q.get("followups") if isinstance(q.get("followups"), list) else []
                        merged = list(existing)
                        seen_fq = {norm(x["q"] if isinstance(x, dict) else x) for x in merged if (isinstance(x, dict) and isinstance(x.get("q"), str)) or isinstance(x, str)}
                        for fu in item["followups"]:
                            key = norm(fu["q"]) if isinstance(fu, dict) and isinstance(fu.get("q"), str) else (norm(fu) if isinstance(fu, str) else "")
                            if key and key in seen_fq:
                                continue
                            if fu not in merged:
                                merged.append(fu)
                                if key:
                                    seen_fq.add(key)
                        updated["followups"] = merged
                    else:
                        updated[field] = item[field]
            if updated.get("topic") != q.get("topic"):
                topic_changes.append(q["id"])
            if "answer" in item and item["answer"] != q["answer"] and "memorization_answer" not in item:
                updated.pop("memorization_answer", None)  # Never keep a stale summary for a new reference.
            if "answer" in item and item["answer"] != q["answer"] and "boundaries" not in item:
                updated.pop("boundaries", None)
            if full_change:
                if algorithm:
                    for field in answer_fields:
                        updated.pop(field, None)
                complete(updated, catalog=topic_catalog(bank))
                content_changes.append(q["id"])
            elif "memorization_answer" in item:
                require_text(item["memorization_answer"], "memorization_answer")
                summary_changes.append(q["id"])
            added_followup_qs = {norm(fu["q"]) for fu in item.get("followups", []) if isinstance(fu, dict) and isinstance(fu.get("q"), str)}
            aliases = [*q.get("aliases", []), *item.get("aliases", [])]
            if item.get("title") and item["title"] != q["title"] and norm(item["title"]) not in added_followup_qs:
                aliases.append(item["title"])
            updated["aliases"] = list(dict.fromkeys(aliases))
            q.clear(); q.update(updated)
        else:
            q = copy.deepcopy(item)
            for field in ("review", "seen_in", "archived_seen_in", "frequency_reset_at", "merge_followups"):
                q.pop(field, None)
            if q.get("section") == "项目":
                if q.get("project_id") not in projects:
                    raise ValueError("请先在 projects 注册项目")
                prefix = projects[q["project_id"]].get("prefix")
                q.pop("experience_id", None)
            elif q.get("section") == "实习/正职":
                if q.get("experience_id") not in experiences:
                    raise ValueError("请先在 experiences 注册实习/正职经历")
                prefix = experiences[q["experience_id"]].get("prefix")
                q["project_id"] = None
            else:
                prefix = {"八股": "BG", "算法": "ALG"}.get(q.get("section"))
                q["project_id"] = None
                q.pop("experience_id", None)
            if not isinstance(prefix, str) or not re.fullmatch(r"[A-Z][A-Z0-9]*", prefix):
                raise ValueError("prefix 无效或分区不正确")
            numbers = [int(m.group(1)) for old in bank["questions"] if (m := re.fullmatch(re.escape(prefix) + r"-(\d+)", old["id"]))]
            q["id"] = f"{prefix}-{max(numbers, default=0) + 1:03d}"
            if q.get("section") in ("项目", "实习/正职") and "display_number" not in q:
                entity_key = "experience_id" if q.get("section") == "实习/正职" else "project_id"
                numbered = [old.get("display_number", old.get("interview_rank", int(old["id"].rsplit("-", 1)[-1]) if old["id"].rsplit("-", 1)[-1].isdigit() else 0)) for old in bank["questions"] if old.get(entity_key) == q.get(entity_key) and old.get("section") == q.get("section")]
                q["display_number"] = max(numbered, default=0) + 1
            complete(q, require_summary=True, catalog=topic_catalog(bank))
            bank["questions"].append(q)
            created.append(q["id"])
            content_changes.append(q["id"])
        requires_evidence = q["section"] == "项目" and (full_change or q["id"] in pending_content)
        if requires_evidence:
            check_project_evidence(q, review, projects)
        if full_change and review["status"] == "pending" and "待核验" not in str(q.get("answer_status", "")):
            raise ValueError(q["id"] + "：未核验答案必须明确设置 answer_status 为待核验")
        if full_change and review["status"] == "verified" and "待核验" in str(q.get("answer_status", "")):
            raise ValueError(q["id"] + "：答案仍为待核验，review 不能标 verified")
        if q["section"] == "算法":
            for field in ("seen_in", "archived_seen_in", "frequency_reset_at", "method_summary", "personal_seen_in"):
                q.pop(field, None)
        else:
            if is_personal or q["section"] not in ("项目", "实习/正职") or cfg.get("count_project_seen_in", False):
                q["seen_in"] = list(dict.fromkeys([*q.get("seen_in", []), name]))
            else:
                q.setdefault("seen_in", [])
            if is_personal:
                q["personal_seen_in"] = list(dict.fromkeys([*q.get("personal_seen_in", []), name]))
        if "priority" not in item:
            q["priority"] = q.get("priority") or cfg.get("priority_tag", "重点高频")
        changes.append(q["id"])
        reviews.append({"question_id": q["id"], "review": review, "resolved_decision": "match" if matches else "new", "requires_project_evidence": requires_evidence})
    if len(set(changes)) != len(changes):
        raise ValueError("导入包不能重复引用同一题；多条原问题通过 coverage 指向同一个 questions 条目")
    if is_personal:
        interviews = bank.setdefault("personal_interviews", [])
        ordered_items = []
        for cov in packet["coverage"]:
            for idx in cov.get("question_indexes", []):
                if 0 <= idx < len(changes):
                    entry = {"raw_question": cov["text"].strip(), "question_id": changes[idx]}
                    if cov.get("reason"):
                        entry["note"] = str(cov["reason"]).strip()
                    ordered_items.append(entry)
        existing_idx = next((i for i, iv in enumerate(interviews) if isinstance(iv, dict) and iv.get("source_name") == name), None)
        now_stamp = dt.datetime.now().strftime("%Y-%m-%d-%H%M%S")
        iv_entry = dict(interviews[existing_idx]) if existing_idx is not None else {
            "id": f"PI-{now_stamp}",
            "source_name": name,
            "created_at": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        }
        iv_entry["company"] = str(source.get("company") or "").strip()
        iv_entry["role"] = str(source.get("role") or "").strip()
        iv_entry["round"] = str(source.get("round") or "").strip()
        iv_entry["date"] = str(source.get("interview_date") or source.get("date") or "").strip()
        iv_entry["result"] = str(source.get("result") or "待结果").strip() or "待结果"
        iv_entry["project_ids"] = list(project_interviews)
        iv_entry["experience_ids"] = list(experience_interviews)
        iv_entry["notes"] = str(source.get("notes") or "").strip()
        iv_entry["raw_text"] = raw
        iv_entry["items"] = ordered_items
        if existing_idx is not None:
            interviews[existing_idx] = iv_entry
        else:
            interviews.append(iv_entry)
    for q in bank["questions"]:
        if q["section"] == "八股" and len(set(q.get("seen_in", []))) >= int(cfg.get("high_freq_min_seen", 3)):
            q["priority"] = q.get("priority") or cfg.get("priority_tag", "重点高频")
    validate(bank)
    print("新增：", ", ".join(created) or "无", "；涉及题号：", ", ".join(dict.fromkeys(changes)))
    safe = re.sub(r'[/\\:\x00-\x1f]', '-', name)[:120]
    source_path = ROOT / "面经/原文" / (safe + ".md")
    in_pending = name in (previous.get("import_reviews") or {})
    if source_path.exists() and source_path.read_text(encoding="utf-8") != raw and not in_pending:
        raise ValueError("同一来源已有不同原文，请确认场次名称，未覆盖")
    if dry_run:
        print("预览通过，未写入文件。")
        print("preview_token:", token)
        return
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    if BANK.read_bytes() != original:
        raise ValueError("题库被另一进程修改，请重新读取后再导入")
    backup = ROOT / "data/backups" / ("bank-" + stamp + ".json")
    write(backup, json.loads(original))
    prune_backups(ROOT / "data/backups", keep=30)
    previous_ids = previous.get("question_ids", [])
    if pending_path.exists() and "question_ids" not in previous:
        previous_ids = [q["id"] for q in bank["questions"]]
    record_path = ROOT / "面经/导入记录" / (stamp + ".json")
    write(record_path, {"workflow_version": 2, "source": source, "new": created, "question_ids": changes, "coverage": packet["coverage"], "reviews": reviews})
    references = {**previous.get("import_reviews", {}), name: {"path": str(record_path.relative_to(ROOT)), "sha256": digest(record_path.read_bytes())}}
    lookup = {q["id"]: q for q in bank["questions"]}
    hashes = {**previous.get("question_hashes", {}), **{i: question_digest(lookup[i]) for i in changes}}
    source_path.parent.mkdir(parents=True, exist_ok=True)
    source_path.write_text(raw, encoding="utf-8")
    # Write bank.json before .export-pending.json so an interrupted write never wedges pending state.
    write(BANK, bank)
    write(pending_path, {**previous, "at": stamp, "reason": "导入后待核验", "question_ids": list(dict.fromkeys([*previous_ids, *content_changes])), "topic_question_ids": list(dict.fromkeys([*previous.get("topic_question_ids", []), *topic_changes])), "memorization_question_ids": list(dict.fromkeys([*previous.get("memorization_question_ids", []), *summary_changes])), "import_reviews": references, "question_hashes": hashes})
    print("已导入并备份。核验完成后运行 finalize，再到软件刷新。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    search = commands.add_parser("search"); search.add_argument("keyword")
    imp = commands.add_parser("import"); imp.add_argument("packet", type=Path); imp.add_argument("--dry-run", action="store_true"); imp.add_argument("--preview-token"); imp.add_argument("--project-interview", action="append", metavar="PROJECT_ID"); imp.add_argument("--experience-interview", action="append", metavar="EXPERIENCE_ID"); imp.add_argument("--personal", action="store_true")
    val = commands.add_parser("validate"); val.add_argument("--check-doc-coverage", action="store_true")
    commands.add_parser("finalize"); commands.add_parser("rollback-pending")
    args = parser.parse_args()
    if args.command in ("finalize", "rollback-pending") or (args.command == "import" and not args.dry_run):
        # Coordinate with Way2Offer's editor.
        (ROOT / "data").mkdir(parents=True, exist_ok=True)
        descriptor = os.open(ROOT / "data/.bank-write.lock", os.O_CREAT | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
        with os.fdopen(descriptor, "wb") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as error:
                raise ValueError("题库正在被另一进程写入，请稍后重试") from error
            run(args)
    else:
        run(args)


def run(args):
    bank = validate(read(BANK))
    if args.command == "search":
        for q in bank["questions"]:
            display = q["id"].rsplit("-", 1)[0] + f"-{int(q['display_number']):03d}" if "display_number" in q else q["id"]
            followup_texts = [f["q"] if isinstance(f, dict) else f for f in q.get("followups", []) if (isinstance(f, dict) and isinstance(f.get("q"), str)) or isinstance(f, str)]
            if args.keyword.casefold() in " ".join([q["id"], display, q["title"], q.get("topic", ""), q.get("algorithm_set", ""), *q.get("aliases", []), *followup_texts]).casefold():
                print(q["id"], "（展示编号 " + display + "）" if display != q["id"] else "", q["section"], q["title"])
    elif args.command == "import":
        import_packet(args.packet, args.dry_run, args.preview_token, args.project_interview, args.personal, args.experience_interview)
    elif args.command == "rollback-pending":
        pending = ROOT / "data/.export-pending.json"
        if pending.exists():
            pending.unlink()
            print("已清除未完成的待审标记 data/.export-pending.json。如题库需回滚，请从 data/backups/ 恢复最近备份。")
        else:
            print("当前没有待审标记。")
    elif args.command == "finalize":
        pending = ROOT / "data/.export-pending.json"
        if pending.exists():
            change = read(pending)
            ids = change.get("question_ids")
            lookup = {q["id"]: q for q in bank["questions"]}
            if ids is not None and any(i not in lookup for i in ids):
                raise ValueError("待审 question_ids 中有不存在的题号")
            for q in bank["questions"]:
                if ids is None or q["id"] in ids:
                    complete(q, require_summary=q["id"] in change.get("question_hashes", {}), catalog=topic_catalog(bank))
                    if q["id"] in change.get("question_hashes", {}) and "待核验" in str(q.get("answer_status", "")):
                        raise ValueError(q["id"] + "：本轮答案仍待核验，不能 finalize")
            summaries = change.get("memorization_question_ids", [])
            lookup = {q["id"]: q for q in bank["questions"]}
            for question_id in summaries:
                if question_id not in lookup or not lookup[question_id].get("memorization_answer", "").strip():
                    raise ValueError(question_id + "：背诵版待补充")
            for question_id in change.get("topic_question_ids", []):
                if question_id not in lookup or not lookup[question_id].get("topic", "").strip():
                    raise ValueError(question_id + "：分类待核验，题号不存在或主题为空")
                validate_topic(lookup[question_id], topic_catalog(bank))
            for question_id in change.get("ranking_question_ids", []):
                if question_id not in lookup or question_id not in change.get("ranking_expected", {}) or "interview_rank" not in lookup[question_id] or lookup[question_id]["interview_rank"] != change["ranking_expected"][question_id]:
                    raise ValueError(question_id + "：项目排序与待审名次不一致")
            for question_id, expected in change.get("numbering_expected", {}).items():
                if question_id not in lookup or lookup[question_id].get("display_number") != expected:
                    raise ValueError(question_id + "：展示编号与待审编号不一致")
            for question_id, expected in change.get("frequency_reset_expected", {}).items():
                q = lookup.get(question_id, {})
                if question_id not in lookup or q.get("seen_in", []) or any(q.get(key) != value for key, value in expected.items()):
                    raise ValueError(question_id + "：次数归零或旧来源归档与待审记录不一致")
            check_import_reviews(change, bank)
            pending.unlink()
        validate_project_docs(bank)
        validate_experience_docs(bank)
        for warning in check_all_doc_coverage(bank):
            print("⚠️ " + warning)
        print("校验通过，待补标记已处理。可在 Way2Offer 刷新；无需构建应用。")
    else:
        doc_count = validate_project_docs(bank)
        exp_doc_count = validate_experience_docs(bank)
        coverage_issues = check_all_doc_coverage(bank)
        if coverage_issues and getattr(args, "check_doc_coverage", False):
            raise ValueError("；".join(coverage_issues))
        for warning in coverage_issues:
            print("⚠️ " + warning)
        exp_count = len(bank.get("experiences", []))
        parts = [f"{len(bank['questions'])} 题", f"{len(bank['projects'])} 项目"]
        if exp_count:
            parts.append(f"{exp_count} 实习/正职")
        if doc_count:
            parts.append(f"{doc_count} 份项目文档")
        if exp_doc_count:
            parts.append(f"{exp_doc_count} 份实习/正职文档")
        print("校验通过：" + "，".join(parts) + "。")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError) as error:
        raise SystemExit("错误：" + str(error))
