#!/usr/bin/env python3
"""Way2Offer runtime library: search, validated import and finalize. No app build or export."""
import argparse
import copy
import datetime as dt
import fcntl
import gzip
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


def write(path, value, compact=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as file:
        if compact:
            json.dump(value, file, ensure_ascii=False, separators=(",", ":"))
        else:
            json.dump(value, file, ensure_ascii=False, indent=2)
            file.write("\n")
        temporary = Path(file.name)
    try:
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def write_backup(folder, stamp, raw_bytes, keep=15):
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / ("bank-" + stamp + ".json.gz")
    with tempfile.NamedTemporaryFile(mode="wb", dir=folder, delete=False) as file:
        with gzip.GzipFile(filename="bank-" + stamp + ".json", mode="wb", fileobj=file, compresslevel=6, mtime=0) as gz:
            gz.write(raw_bytes)
        temporary = Path(file.name)
    try:
        os.replace(temporary, target)
    finally:
        temporary.unlink(missing_ok=True)
    prune_backups(folder, keep=keep)
    return target


def prune_backups(folder, keep=15):
    if keep <= 0 or not folder.exists():
        return
    backups = sorted(
        (p for p in folder.iterdir() if p.is_file() and (p.name.endswith(".json") or p.name.endswith(".json.gz"))),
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
        if "followups" in q:
            if not isinstance(q["followups"], list):
                raise ValueError(q["id"] + "：followups 格式错误")
            for v in q["followups"]:
                if isinstance(v, str):
                    continue
                if not (isinstance(v, dict) and isinstance(v.get("q"), str) and v["q"] and isinstance(v.get("a"), str) and v["a"]):
                    raise ValueError(q["id"] + "：followups 格式错误")
                for f_seen in ("seen_in", "personal_seen_in"):
                    if f_seen in v and (not isinstance(v[f_seen], list) or any(not isinstance(s, str) for s in v[f_seen])):
                        raise ValueError(q["id"] + "：followups." + f_seen + " 必须是字符串数组")
        if "practice_links" in q:
            if not isinstance(q["practice_links"], list):
                raise ValueError(q["id"] + "：practice_links 必须是对象数组")
            for pl in q["practice_links"]:
                if not isinstance(pl, dict) or pl.get("kind") not in ("project", "experience"):
                    raise ValueError(q["id"] + "：practice_links.kind 必须为 project 或 experience")
                if not isinstance(pl.get("content"), str) or not pl["content"].strip():
                    raise ValueError(q["id"] + "：practice_links.content 必须是非空字符串")
                for opt in ("entity_id", "entity_name", "oral_hook"):
                    if opt in pl and not isinstance(pl[opt], str):
                        raise ValueError(q["id"] + "：practice_links." + opt + " 必须是字符串")
                if "question_ids" in pl and (not isinstance(pl["question_ids"], list) or any(not isinstance(s, str) for s in pl["question_ids"])):
                    raise ValueError(q["id"] + "：practice_links.question_ids 必须是字符串数组")
    if "memorization_bank_ids" in bank:
        selected = bank["memorization_bank_ids"]
        if not isinstance(selected, list) or any(not isinstance(i, str) or i not in ids for i in selected) or len(set(selected)) != len(selected):
            raise ValueError("memorization_bank_ids 必须是不重复且存在的题号数组，由用户在软件内维护")
    if "pinned_question_ids" in bank:
        pinned = bank["pinned_question_ids"]
        if not isinstance(pinned, list) or any(not isinstance(i, str) or not i.strip() for i in pinned) or len(set(pinned)) != len(pinned):
            raise ValueError("pinned_question_ids 必须是不重复的非空题号数组")
    if "starred_question_ids" in bank:
        starred = bank["starred_question_ids"]
        if not isinstance(starred, list) or any(not isinstance(i, str) or not i.strip() for i in starred) or len(set(starred)) != len(starred):
            raise ValueError("starred_question_ids 必须是不重复的非空题号数组")
    if "personal_interview_categories" in bank:
        cats = bank["personal_interview_categories"]
        if not isinstance(cats, list) or any(not isinstance(v, str) or not v.strip() for v in cats):
            raise ValueError("personal_interview_categories 必须是非空字符串数组")
    if "personal_interviews" in bank:
        if not isinstance(bank["personal_interviews"], list):
            raise ValueError("personal_interviews 必须是数组")
        for pi in bank["personal_interviews"]:
            if not isinstance(pi, dict):
                raise ValueError("personal_interviews 条目必须是对象")
            status = pi.get("project_review_status")
            if status is not None and status not in ("pending", "confirmed"):
                raise ValueError("personal_interviews.project_review_status 只能为 pending 或 confirmed")
            if "category" in pi and not isinstance(pi["category"], str):
                raise ValueError("personal_interviews.category 必须是字符串")
            if "jd_id" in pi and not isinstance(pi["jd_id"], str):
                raise ValueError("personal_interviews.jd_id 必须是字符串")
            if "previous_interview_id" in pi and not isinstance(pi["previous_interview_id"], str):
                raise ValueError("personal_interviews.previous_interview_id 必须是字符串")
            if "items" in pi:
                if not isinstance(pi["items"], list):
                    raise ValueError("personal_interviews.items 必须是数组")
                for entry in pi["items"]:
                    if not isinstance(entry, dict):
                        raise ValueError("personal_interviews.items 条目必须是对象")
                    for list_key in ("linked_question_ids", "project_ids", "experience_ids", "covered_points", "missed"):
                        if list_key in entry and (not isinstance(entry[list_key], list) or any(not isinstance(v, str) for v in entry[list_key])):
                            raise ValueError("personal_interviews.items." + list_key + " 必须是字符串数组")
                    if "followups" in entry:
                        fups = entry["followups"]
                        if not isinstance(fups, list):
                            raise ValueError("personal_interviews.items.followups 必须是数组")
                        for fu in fups:
                            if isinstance(fu, str):
                                continue
                            if not isinstance(fu, dict) or not isinstance(fu.get("q"), str) or ("a" in fu and fu["a"] is not None and not isinstance(fu["a"], str)):
                                raise ValueError("personal_interviews.items.followups 条目必须为字符串或包含 q/a 字符串的对象")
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
    valid_followup = lambda f: (
        isinstance(f, dict)
        and all(isinstance(f.get(k), str) and f[k].strip() for k in ("q", "a"))
        and all(
            f_seen not in f or (isinstance(f[f_seen], list) and all(isinstance(s, str) for s in f[f_seen]))
            for f_seen in ("seen_in", "personal_seen_in")
        )
    )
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
        skipped = entry.get("skipped", False)
        if not isinstance(skipped, bool):
            raise ValueError("coverage.skipped 必须为布尔值")
        if skipped and indexes:
            raise ValueError("coverage.skipped 为 true 时 question_indexes 必须为空数组")
        if len(indexes) != 1:
            require_text(entry.get("reason"), "拆题、跳过或待处理项的 coverage.reason")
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


RAW_STUB_PATTERNS = (
    "题库整理见 questions",
    "题库整理见questions",
    "原题已整理进 questions",
    "原题已整理进questions",
    "已整理进 questions",
    "已整理进questions",
    "原题见 questions",
    "原题见questions",
    "见 questions",
    "见questions",
    "省略原文",
    "原文略",
    "仅摘要",
    "详见原帖",
    "待补原文",
    "原始答案较长，截图归档",
    "这里只逐题保留问题",
    "截图归档在同目录",
)
RAW_IMAGE_EXTS = (".png", ".jpg", ".jpeg", ".webp", ".heic", ".gif", ".bmp", ".pdf")
ALLOWED_IMPORT_SOURCE_KEYS = {
    "name", "kind", "is_personal", "project_review_status",
    "interview_date", "date", "company", "role", "round", "category", "result",
    "jd_id", "previous_interview_id", "notes", "post_time",
    "raw_text", "raw_file", "raw_sha256",
    "project_interview_id", "project_interview_ids",
    "experience_interview_id", "experience_interview_ids",
}
DATE_FIELD_RE = re.compile(r"^(?:\d{4}-\d{2}(?:-\d{2})?|未知|未知日期)$")


def validate_raw_text(raw):
    if not isinstance(raw, str) or not raw.strip():
        raise ValueError("source.name 和 source.raw_text 必须保留来源和原文")
    text = raw.strip()
    compact = re.sub(r"\s+", " ", text).casefold()
    if any(marker.casefold() in compact for marker in RAW_STUB_PATTERNS):
        raise ValueError("source.raw_text 不能用摘要、省略回答或占位说明替代，必须保留脱敏后的完整面经原文")
    without_imgs = re.sub(r"!\[[^\]]*\]\([^)]+\)", "", text).strip()
    if not without_imgs or (without_imgs != text and len(re.sub(r"\s+", "", without_imgs)) < 15):
        raise ValueError("source.raw_text 不能仅引用截图/图片，必须将图片内容完整转写为纯文本后存储")
    return text


def validate_source_meta(source):
    unknown = sorted(set(source.keys()) - ALLOWED_IMPORT_SOURCE_KEYS)
    if unknown:
        raise ValueError(f"source 包含未登记字段（会破坏结构化存储与多端同步）：{', '.join(unknown)}")
    require_text(source.get("company"), "source.company（未知或匿名公司请明确填「未知」或「某小厂」）")
    for field in ("round", "role", "category", "result", "notes", "post_time", "jd_id", "previous_interview_id"):
        if field in source and source[field] is not None and not isinstance(source[field], str):
            raise ValueError(f"source.{field} 必须为字符串")
    for dfield in ("interview_date", "date"):
        val = source.get(dfield)
        if val is not None and val != "":
            if not isinstance(val, str) or not DATE_FIELD_RE.match(val.strip()):
                raise ValueError(f"source.{dfield} 格式须为 YYYY-MM-DD、YYYY-MM 或「未知」")
    kind = source.get("kind")
    if kind is not None and kind != "":
        if kind not in ("interview", "personal", "compilation"):
            raise ValueError("source.kind 只能为 interview、personal 或 compilation")


def find_raw_dir_images():
    raw_dir = ROOT / "面经/原文"
    if not raw_dir.exists():
        return []
    return sorted(
        p.relative_to(ROOT).as_posix()
        for p in raw_dir.rglob("*")
        if p.is_file() and p.suffix.lower() in RAW_IMAGE_EXTS
    )


def safe_source_slug(name):
    cleaned = re.sub(r'[/\\:\x00-\x1f]', '-', name.strip()).strip(".")
    if len(cleaned) > 100:
        return cleaned[:100] + "-" + digest(name.strip().encode("utf-8"))[:8]
    return cleaned or digest(name.encode("utf-8"))[:12]


def raw_source_path(name):
    legacy = ROOT / "面经/原文" / (re.sub(r'[/\\:\x00-\x1f]', '-', name)[:120] + ".md")
    if legacy.exists():
        return legacy
    return ROOT / "面经/原文" / (safe_source_slug(name) + ".md")


def slim_record_source(source, raw_rel, raw_sha256):
    out = {k: v for k, v in source.items() if k != "raw_text"}
    out["raw_file"] = raw_rel
    out["raw_sha256"] = raw_sha256
    return out


def resolve_record_raw_text(record):
    source = record.get("source") if isinstance(record, dict) else None
    if not isinstance(source, dict):
        return ""
    raw_file = source.get("raw_file")
    if isinstance(raw_file, str) and raw_file.strip():
        target = (ROOT / raw_file).resolve()
        raw_root = (ROOT / "面经/原文").resolve()
        if not target.is_relative_to(raw_root) or not target.is_file():
            raise ValueError(f"关联的面经原文缺失或路径越界：{raw_file}")
        if target.suffix.lower() in RAW_IMAGE_EXTS:
            raise ValueError(f"面经原文必须先转写为纯文本 Markdown，禁止直接引用图片/PDF：{raw_file}")
        raw_bytes = target.read_bytes()
        expected = source.get("raw_sha256")
        if isinstance(expected, str) and expected.strip() and digest(raw_bytes) != expected:
            raise ValueError(f"关联的面经原文已被篡改，SHA-256 不一致：{raw_file}")
        return raw_bytes.decode("utf-8")
    raw = source.get("raw_text")
    return raw if isinstance(raw, str) else ""


def remove_duplicate_records(source_name, keep_path):
    rec_dir = ROOT / "面经/导入记录"
    if not rec_dir.exists():
        return 0
    keep_resolved = keep_path.resolve()
    removed = 0
    for candidate in list(rec_dir.glob("*.json")):
        if candidate.resolve() == keep_resolved:
            continue
        try:
            data = read(candidate)
        except Exception:
            continue
        src = data.get("source") if isinstance(data, dict) else None
        if isinstance(src, dict) and src.get("name") == source_name:
            candidate.unlink(missing_ok=True)
            removed += 1
    return removed


INTERVIEW_META_LINE_RE = re.compile(
    r"^(?:[-*•]\s*)?(?:公司|岗位|职位|部门|方向|招聘类型|批次|面试日期|日期|时间|轮次|来源|链接|原帖|出处|原文说明|整理说明|备注|标题|作者|背景|时长|结果|状态|薪资|地点|城市|base|面试岗位|投递岗位|面试公司)\s*[：:]",
    re.I,
)
INTERVIEW_URL_RE = re.compile(r"https?://\S+", re.I)
INTERVIEW_SECTION_LINE_RE = re.compile(
    r"^(?:[一二三四五六七八九十]+[、.．]|#+|\d+[、.)])\s*(?:八股|项目|实习|算法|手撕|场景|系统设计|基础|综合|反问|常规|口述|问答|面经|一面|二面|三面|终面|HR面|技术面)(?:部分|环节|问题|题|拷打|相关|相关实际提问)?[：:]*$"
)
INTERVIEW_FILLER_LINES = {
    "自我介绍", "介绍一下自己", "反问", "反问环节", "项目介绍", "项目拷打",
    "实习拷打", "手撕", "手撕代码", "手撕算法", "算法", "算法题", "八股",
    "常规问题", "黑马点评相关实际提问", "项目相关实际提问", "原文说明",
}
INTERVIEW_SYNONYM_RULES = (
    (re.compile(r"如何|怎么实现|怎么做|怎么解决|怎样|咋"), "怎么"),
    (re.compile(r"啥"), "什么"),
    (re.compile(r"为何"), "为什么"),
    (re.compile(r"哪些"), "什么"),
    (re.compile(r"底层原理|底层实现|实现原理"), "原理"),
    (re.compile(r"有什么区别|有何区别|异同"), "区别"),
    (re.compile(r"面试官问|请问|追问|继续问|简单说一下|详细说一下|说一下|讲一下|讲讲|说说|聊一下|聊聊|介绍一下|介绍下|能不能|你知道|你了解|了解吗|知道吗|请"), ""),
)


def normalize_interview_lines(raw_text, company=""):
    raw_lines = [ln.strip() for ln in (raw_text or "").splitlines() if ln.strip()]
    lines = []
    for idx, ln in enumerate(raw_lines):
        if INTERVIEW_META_LINE_RE.match(ln) or INTERVIEW_URL_RE.search(ln):
            continue
        if idx == 0 and (
            ln.startswith("#")
            or re.search(r"202[3-7]", ln)
            or (company and company != "其他" and company.casefold() in ln.casefold() and len(ln) <= 60)
            or re.search(r"(?:面经|一面|二面|三面|终面|凉经|笔试|HR面)$", ln)
        ):
            continue
        cleaned = re.sub(r"^(?:#+\s*|\d{1,2}[\.、\)]\s*|[-*•]\s+|Q\d+[：:\.\s]*)", "", ln, flags=re.I).strip()
        if not cleaned or INTERVIEW_SECTION_LINE_RE.match(ln) or cleaned.endswith(("相关实际提问：", "相关实际提问:")):
            continue
        strict = re.sub(r"[\s？?！!。，,、：:；;“”\"'（）()【】\[\]`·—\-_/|]+", "", cleaned.casefold())
        if len(strict) < 4 or strict in INTERVIEW_FILLER_LINES:
            continue
        normalized = strict
        for pattern, replacement in INTERVIEW_SYNONYM_RULES:
            normalized = pattern.sub(replacement, normalized)
        normalized = re.sub(r"[吗呢吧呀啊]+$", "", normalized)
        if len(normalized) >= 4 and normalized not in INTERVIEW_FILLER_LINES:
            lines.append(normalized)
    return lines


def interview_body_fingerprint(raw_text, company=""):
    body = "".join(normalize_interview_lines(raw_text, company))
    if len(body) < 10:
        body = re.sub(r"\s+", "", raw_text or "").casefold()
    return digest(body.encode("utf-8"))[:16]


def _char_ngrams(text, n):
    if len(text) < n:
        return {text} if text else set()
    return {text[i:i + n] for i in range(len(text) - n + 1)}


def _compare_interview_bodies(lines_a, body_a, g4_a, comp_a, lines_b, body_b, g4_b, comp_b):
    if len(body_a) >= 20 and body_a == body_b:
        return ("精准同正文", 1.0, 1.0, 1.0, len(lines_a))
    min_len, max_len = min(len(body_a), len(body_b)), max(len(body_a), len(body_b))
    # Length-ratio floor (>=0.10) avoids flagging a single session against a huge multi-interview compilation note.
    if min_len < 20 or min_len / max_len < 0.10 or not g4_a or not g4_b:
        return None
    inter4 = len(g4_a & g4_b)
    if inter4 < 10:
        return None
    j4 = inter4 / len(g4_a | g4_b)
    c4 = inter4 / min(len(g4_a), len(g4_b))
    if min_len >= 40 and j4 >= 0.45:
        return ("高度相似", j4, c4, 0.0, 0)
    if c4 < 0.50 and j4 < 0.30:
        return None
    fa = [x for x in lines_a if len(x) >= 5]
    fb = [x for x in lines_b if len(x) >= 5]
    if not fa or not fb:
        return None
    short_l, long_l = (fa, fb) if len(fa) <= len(fb) else (fb, fa)
    long_sets = [_char_ngrams(x, 2) for x in long_l]
    hits = 0
    for sx in short_l:
        ss = _char_ngrams(sx, 2)
        if ss and any(
            len(ss & ls) / max(len(ss | ls), 1) >= 0.55 or (len(sx) >= 7 and len(ss & ls) / len(ss) >= 0.78)
            for ls in long_sets
        ):
            hits += 1
    lr = hits / len(short_l)
    same_comp = bool(comp_a and comp_b and comp_a != "其他" and comp_a == comp_b)
    if c4 >= 0.92 and lr >= 0.90 and hits >= 1:
        return ("逐字子集重复", j4, c4, lr, hits)
    if min_len >= 40:
        if c4 >= 0.70 and lr >= 0.60 and hits >= 3:
            return ("子集/扩写重复", j4, c4, lr, hits)
        if j4 >= 0.30 and lr >= 0.55 and hits >= 5:
            return ("同义改写重复", j4, c4, lr, hits)
        if same_comp and c4 >= 0.52 and lr >= 0.55 and hits >= 6:
            return ("同公司改写重复", j4, c4, lr, hits)
    return None


def find_duplicate_interview(raw_text, bank, exclude_name="", company=""):
    cand_comp = normalize_company(company, exclude_name)
    cand_lines = normalize_interview_lines(raw_text, cand_comp)
    cand_body = "".join(cand_lines)
    if len(cand_body) < 20:
        return None
    cand_g4 = _char_ngrams(cand_body, 4)
    exclude_raw = raw_source_path(exclude_name).resolve() if exclude_name else None
    seen_files, best = set(), None

    def check_existing(ex_name, ex_comp, ex_raw):
        nonlocal best
        if not ex_raw or ex_name == exclude_name:
            return
        ex_lines = normalize_interview_lines(ex_raw, ex_comp)
        ex_body = "".join(ex_lines)
        if len(ex_body) < 20:
            return
        res = _compare_interview_bodies(cand_lines, cand_body, cand_g4, cand_comp, ex_lines, ex_body, _char_ngrams(ex_body, 4), ex_comp)
        if res is None:
            return
        score = (1 if res[0] == "精准同正文" else 0, max(res[1], res[2]), res[3])
        if best is None or score > best[0]:
            best = (score, ex_name, res)

    for pi in (bank.get("personal_interviews") or []) if isinstance(bank, dict) else []:
        if not isinstance(pi, dict):
            continue
        ex_name = str(pi.get("source_name") or pi.get("name") or "").strip()
        ex_raw = str(pi.get("raw_text") or "").strip()
        if not ex_raw and ex_name:
            sp = raw_source_path(ex_name)
            if sp.exists():
                seen_files.add(sp.resolve())
                ex_raw = sp.read_text(encoding="utf-8", errors="ignore").strip()
        check_existing(ex_name, normalize_company(pi.get("company"), ex_name), ex_raw)

    rec_dir = ROOT / "面经/导入记录"
    if rec_dir.exists():
        for rf in sorted(rec_dir.glob("*.json")):
            try:
                rec = read(rf)
            except Exception:
                continue
            src = rec.get("source") if isinstance(rec, dict) else None
            if not isinstance(src, dict) or not src.get("name"):
                continue
            ex_name = str(src["name"]).strip()
            if src.get("raw_file"):
                seen_files.add((ROOT / src["raw_file"]).resolve())
            if ex_name == exclude_name:
                continue
            try:
                ex_raw = resolve_record_raw_text(rec).strip()
            except ValueError:
                continue
            check_existing(ex_name, normalize_company(src.get("company"), ex_name), ex_raw)

    raw_dir = ROOT / "面经/原文"
    if raw_dir.exists():
        for f in sorted(raw_dir.rglob("*")):
            if not f.is_file() or f.suffix.lower() not in (".md", ".txt") or f.name == ".DS_Store":
                continue
            resolved = f.resolve()
            if resolved in seen_files or (exclude_raw and resolved == exclude_raw):
                continue
            ex_name = f.parent.name if f.stem in ("原文", "面经") and f.parent != raw_dir else f.stem
            if ex_name == exclude_name:
                continue
            ex_raw = f.read_text(encoding="utf-8", errors="ignore").strip()
            check_existing(ex_name, normalize_company("", ex_name + " " + ex_raw[:80]), ex_raw)

    return (best[1], best[2]) if best else None


def _assert_not_duplicate_interview(raw, bank, name, company, in_pending, allow_similar):
    if in_pending or allow_similar:
        return
    dup = find_duplicate_interview(raw, bank, exclude_name=name, company=company)
    if dup is None:
        return
    matched_name, (reason, j4, c4, lr, _hits) = dup
    raise ValueError(
        f"检测到疑似重复面经（{reason}，与已有场次「{matched_name}」高度重合，j4={j4:.2f}/c4={c4:.2f}/lr={lr:.2f}）。"
        "请核对后直接复用已有场次；若确认为独立场次，请显式传入 --allow-similar 重新预览并导入"
    )


def normalize_question_text(text):
    cleaned = re.sub(r"^(?:Q\d+[：:\.\s]*|\d{1,2}[\.、\)]\s*)", "", str(text or "").strip(), flags=re.I)
    strict = re.sub(r"[\s？?！!。，,、：:；;“”\"'（）()【】\[\]`·—\-_/|]+", "", cleaned.casefold())
    strict = re.sub(r"(?:怎么|如何)(?:实现|解决|处理|做)", "怎么", strict)
    for pattern, replacement in INTERVIEW_SYNONYM_RULES:
        strict = pattern.sub(replacement, strict)
    return re.sub(r"[吗呢吧呀啊]+$", "", strict)


def _question_text_similar(text_a, text_b):
    na, nb = normalize_question_text(text_a), normalize_question_text(text_b)
    if not na or not nb:
        return False, 0.0
    if na == nb and len(na) >= 4:
        return True, 1.0
    if min(len(na), len(nb)) < 6:
        return False, 0.0
    ga, gb = _char_ngrams(na, 2), _char_ngrams(nb, 2)
    inter = len(ga & gb)
    j2 = inter / max(len(ga | gb), 1)
    c2 = inter / max(min(len(ga), len(gb)), 1)
    if j2 >= 0.65 or (min(len(na), len(nb)) >= 8 and c2 >= 0.88 and j2 >= 0.55):
        return True, j2
    return False, j2


def _question_scope(q):
    sec = q.get("section")
    return (sec, q.get("project_id") if sec == "项目" else None, q.get("experience_id") if sec == "实习/正职" else None)


def _followup_q_text(entry):
    if isinstance(entry, dict) and isinstance(entry.get("q"), str):
        return entry["q"]
    return entry if isinstance(entry, str) else ""


def find_duplicate_question(title, scope, bank, exclude_id=None):
    best = None
    for q in bank.get("questions", []):
        if q.get("status") == "deprecated" or q.get("id") == exclude_id or _question_scope(q) != scope:
            continue
        candidates = [("主干", q["title"]), *[("别名", a) for a in (q.get("aliases") or [])], *[("追问", _followup_q_text(f)) for f in (q.get("followups") or [])]]
        for kind, text in candidates:
            hit, score = _question_text_similar(title, text)
            if not hit:
                continue
            rank = (1 if score == 1.0 else 0, 1 if kind != "追问" else 0, score)
            if best is None or rank > best[0]:
                best = (rank, q["id"], kind, text, score)
    return best[1:] if best else None


def _validate_question_followups_and_aliases(target_q, bank, allow_similar, existing_followup_qs=None, new_aliases=None):
    scope = _question_scope(target_q)
    tid = target_q.get("id")
    title = target_q.get("title", "")
    active_others = [q for q in bank.get("questions", []) if q.get("status") != "deprecated" and q.get("id") != tid and _question_scope(q) == scope]

    if not allow_similar:
        fus = [_followup_q_text(f) for f in (target_q.get("followups") or []) if _followup_q_text(f).strip()]
        prev_keys = existing_followup_qs or set()
        for i, fq in enumerate(fus):
            sim_title, _ = _question_text_similar(fq, title)
            if sim_title:
                raise ValueError(f"{tid or title}：追问「{fq}」与主干高度重复，请删除或改写为延伸追问（确需保留可传 --allow-similar）")
            for prev_fq in fus[:i]:
                sim_fu, _ = _question_text_similar(fq, prev_fq)
                if sim_fu:
                    raise ValueError(f"{tid or title}：追问「{fq}」与同题追问「{prev_fq}」高度重复，请合并去重（确需保留可传 --allow-similar）")
            nfq = normalize_question_text(fq)
            if len(nfq) >= 4 and nfq not in prev_keys:
                for other in active_others:
                    if _question_text_similar(fq, other["title"])[0]:
                        raise ValueError(f"{tid or title}：新增追问「{fq}」与已有独立活跃题 {other['id']}（{other['title']}）高度重合，请改为关联旧题、将细节并入旧题并用 related_ids 互引，或收窄为当前题独有视角（确需保留可传 --allow-similar）")
                    for other_fu in (other.get("followups") or []):
                        ofq = _followup_q_text(other_fu)
                        if ofq and _question_text_similar(fq, ofq)[0]:
                            raise ValueError(f"{tid or title}：新增追问「{fq}」与活跃题 {other['id']} 的追问「{ofq}」高度重合，同一知识点全库只在一处保留完整版，请合并至主归属题并用 related_ids 互引（确需保留可传 --allow-similar）")

    for alias in (new_aliases or []):
        na = normalize_question_text(alias)
        if len(na) < 4:
            continue
        for other in active_others:
            if any(normalize_question_text(t) == na for t in [other["title"], *(other.get("aliases") or [])]):
                raise ValueError(f"{tid or title}：别名「{alias}」与已有活跃题 {other['id']}（{other['title']}）冲突，禁止跨题重复挂载 aliases")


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
        record_raw = resolve_record_raw_text(record)
        validate_raw_text(record_raw)
        check_coverage(record["coverage"], len(record["reviews"]), record_raw)
        if any(not e["question_indexes"] and not e.get("skipped") for e in record["coverage"]):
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


def _append_followup_source(fu, source_name, is_personal=False):
    if not isinstance(fu, dict) or not source_name:
        return
    fu["seen_in"] = list(dict.fromkeys([*(fu.get("seen_in") or []), source_name]))
    if is_personal:
        fu["personal_seen_in"] = list(dict.fromkeys([*(fu.get("personal_seen_in") or []), source_name]))


def _find_followup_index(followups, ref):
    if isinstance(ref, int) and not isinstance(ref, bool):
        return ref if 0 <= ref < len(followups) else None
    if not isinstance(ref, str) or not ref.strip():
        return None
    target_norm = normalize_question_text(ref)
    for idx, fu in enumerate(followups):
        fq = _followup_q_text(fu)
        if fq and normalize_question_text(fq) == target_norm:
            return idx
    for idx, fu in enumerate(followups):
        fq = _followup_q_text(fu)
        if fq and _question_text_similar(ref, fq)[0]:
            return idx
    return None


def reconcile_personal_seen_in(bank, source_name, linked_ids, previous_linked_ids=None):
    source_name = str(source_name or "").strip()
    if not source_name:
        return
    still_linked_by_others = set()
    active_followup_refs = {}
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
            for ref in entry.get("linked_followups") or []:
                if isinstance(ref, dict):
                    rqid = str(ref.get("question_id") or "").strip()
                    rq = str(ref.get("q") or "").strip()
                    if rqid and rq:
                        still_linked_by_others.add(rqid)
                        active_followup_refs.setdefault(rqid, []).append(rq)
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
        fups = q.get("followups")
        if isinstance(fups, list) and fups:
            hit_indexes = set()
            for ref_q in active_followup_refs.get(qid, []):
                fidx = _find_followup_index(fups, ref_q)
                if fidx is not None:
                    hit_indexes.add(fidx)
            for idx, fu in enumerate(fups):
                if not isinstance(fu, dict):
                    continue
                fp_seen = list(fu.get("personal_seen_in") or [])
                f_had = source_name in fp_seen
                if idx in hit_indexes:
                    _append_followup_source(fu, source_name, is_personal=True)
                elif f_had:
                    next_fp = [s for s in fp_seen if s != source_name]
                    if next_fp:
                        fu["personal_seen_in"] = next_fp
                    else:
                        fu.pop("personal_seen_in", None)
                    next_fs = [s for s in (fu.get("seen_in") or []) if s != source_name]
                    if next_fs:
                        fu["seen_in"] = next_fs
                    else:
                        fu.pop("seen_in", None)


def import_personal_packet(
    original, bank, packet_bytes, packet, source, name, raw,
    dry_run, preview_token, project_interviews, experience_interviews,
    project_ids, experience_ids, allow_similar=False,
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
        linked_followups = []
        raw_lf = entry.get("linked_followups")
        if raw_lf is not None:
            if not isinstance(raw_lf, list):
                raise ValueError(f"items[{idx}].linked_followups 必须是数组")
            for lf in raw_lf:
                if isinstance(lf, str) and len(linked) == 1:
                    lf_qid, lf_q = linked[0], lf.strip()
                elif isinstance(lf, dict):
                    lf_qid = str(lf.get("question_id") or (linked[0] if len(linked) == 1 else "")).strip()
                    lf_q = str(lf.get("q") or "").strip()
                else:
                    raise ValueError(f"items[{idx}].linked_followups 条目必须包含 question_id 与 q")
                if not lf_qid or lf_qid not in lookup or not lf_q:
                    raise ValueError(f"items[{idx}].linked_followups 引用了无效题号或空追问：{lf}")
                fidx = _find_followup_index(lookup[lf_qid].get("followups") or [], lf_q)
                if fidx is None:
                    raise ValueError(f"items[{idx}].linked_followups 未在 {lf_qid} 中找到追问：{lf_q}")
                canonical_q = _followup_q_text(lookup[lf_qid]["followups"][fidx])
                if lf_qid not in linked:
                    linked.append(lf_qid)
                if lf_qid not in all_linked_ids:
                    all_linked_ids.append(lf_qid)
                ref_obj = {"question_id": lf_qid, "q": canonical_q}
                if ref_obj not in linked_followups:
                    linked_followups.append(ref_obj)
        item_followups = []
        seen_fup_idx = {}
        raw_fups = entry.get("followups")
        if raw_fups is not None:
            if not isinstance(raw_fups, list):
                raise ValueError(f"items[{idx}].followups 必须是数组")
            for f in raw_fups:
                if isinstance(f, str):
                    fq, fa = f.strip(), ""
                elif isinstance(f, dict) and isinstance(f.get("q"), str):
                    fq = f["q"].strip()
                    raw_a = f.get("a")
                    if raw_a is not None and not isinstance(raw_a, str):
                        raise ValueError(f"items[{idx}].followups.a 必须是字符串")
                    fa = (raw_a or "").strip()
                else:
                    raise ValueError(f"items[{idx}].followups 条目必须为字符串或包含 q/a 的对象")
                if not fq:
                    continue
                if fq in seen_fup_idx:
                    if fa and not item_followups[seen_fup_idx[fq]].get("a"):
                        item_followups[seen_fup_idx[fq]]["a"] = fa
                    continue
                obj = {"q": fq}
                if fa:
                    obj["a"] = fa
                seen_fup_idx[fq] = len(item_followups)
                item_followups.append(obj)
        item_out = {
            "id": str(entry.get("id") or f"item-{idx + 1}").strip() or f"item-{idx + 1}",
            "raw_question": rq,
            "question_id": linked[0] if linked else "",
        }
        if item_followups:
            item_out["followups"] = item_followups
        if linked:
            item_out["linked_question_ids"] = linked
        if linked_followups:
            item_out["linked_followups"] = linked_followups
        if item_pids:
            item_out["project_ids"] = item_pids
        if item_eids:
            item_out["experience_ids"] = item_eids
        for eval_key in ("covered_points", "missed"):
            raw_pts = entry.get(eval_key)
            if raw_pts is not None:
                if not isinstance(raw_pts, list) or any(not isinstance(v, str) for v in raw_pts):
                    raise ValueError(f"items[{idx}].{eval_key} 必须是字符串数组")
                cleaned_pts = list(dict.fromkeys(v.strip() for v in raw_pts if v.strip()))
                if cleaned_pts:
                    item_out[eval_key] = cleaned_pts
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
        + (b"\x00allow_similar" if allow_similar else b"")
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
    if "category" in source:
        cat_val = str(source.get("category") or "").strip()
        iv_entry["category"] = cat_val
        if cat_val:
            cur_cats = list(bank.get("personal_interview_categories") or ["日常实习", "暑期实习", "秋招", "春招", "社招"])
            if cat_val not in cur_cats:
                cur_cats.append(cat_val)
                bank["personal_interview_categories"] = cur_cats
    iv_entry["result"] = str(source.get("result") or "待结果").strip() or "待结果"
    if "jd_id" in source:
        iv_entry["jd_id"] = str(source.get("jd_id") or "").strip()
    if "previous_interview_id" in source:
        iv_entry["previous_interview_id"] = str(source.get("previous_interview_id") or "").strip()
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
    source_path = raw_source_path(name)
    pending_path = ROOT / "data/.export-pending.json"
    previous = read(pending_path) if pending_path.exists() else {}
    in_pending = name in (previous.get("import_reviews") or {})
    same_raw_existing = source_path.exists() and source_path.read_text(encoding="utf-8") == raw
    if source_path.exists() and not same_raw_existing and not in_pending:
        raise ValueError("同一来源已有不同原文，请确认场次名称，未覆盖")
    _assert_not_duplicate_interview(raw, bank, name, source.get("company") or "", in_pending or same_raw_existing, allow_similar)
    if dry_run:
        print("预览通过，未写入文件。")
        print("preview_token:", token)
        return
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    if BANK.read_bytes() != original:
        raise ValueError("题库被另一进程修改，请重新读取后再导入")
    write_backup(ROOT / "data/backups", stamp, original, keep=15)
    source_path.parent.mkdir(parents=True, exist_ok=True)
    source_path.write_text(raw, encoding="utf-8")
    raw_rel = source_path.relative_to(ROOT).as_posix()
    raw_sha = digest(source_path.read_bytes())
    record_path = ROOT / "面经/导入记录" / (safe_source_slug(name) + ".json")
    write(record_path, {"workflow_version": 2, "source": slim_record_source(source, raw_rel, raw_sha), "new": [], "question_ids": all_linked_ids, "personal_items": normalized_items, "coverage": [], "reviews": []}, compact=True)
    remove_duplicate_records(name, record_path)
    references = {**previous.get("import_reviews", {}), name: {"path": record_path.relative_to(ROOT).as_posix(), "sha256": digest(record_path.read_bytes())}}
    updated_lookup = {q["id"]: q for q in bank["questions"]}
    hashes = {**previous.get("question_hashes", {}), **{i: question_digest(updated_lookup[i]) for i in all_linked_ids if i in updated_lookup}}
    write(BANK, bank)
    write(pending_path, {**previous, "at": stamp, "reason": "个人面经导入待核验", "question_ids": list(dict.fromkeys(previous.get("question_ids", []))), "import_reviews": references, "question_hashes": hashes})
    print("已导入个人面经并备份。核验完成后运行 finalize，再到软件刷新。")


def import_packet(path, dry_run, preview_token=None, project_interview=None, personal=False, experience_interview=None, allow_similar=False):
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
    if not isinstance(name, str) or not name.strip():
        raise ValueError("source.name 和 source.raw_text 必须保留来源和原文")
    validate_raw_text(raw)
    validate_source_meta(source)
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
            project_ids, experience_ids, allow_similar=allow_similar,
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
        + (b"\x00allow_similar" if allow_similar else b"")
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
            if matches and matches[0].get("status") == "deprecated" and not allow_similar:
                resolved = build_active_id_resolver(bank)(matches[0]["id"])
                hint = f"（已合并至活跃主卡 {resolved}），请直接关联 {resolved}" if resolved != matches[0]["id"] else "，请关联对应活跃主卡或传 --allow-similar"
                raise ValueError(f"{matches[0]['id']} 已废弃{hint}")
        else:
            def _title_match(q):
                return (
                    (not item.get("section") or q["section"] == item.get("section"))
                    and (q.get("project_id") if q["section"] == "项目" else None)
                    == (item.get("project_id") if item.get("section") == "项目" else None)
                    and (q.get("experience_id") if q["section"] == "实习/正职" else None)
                    == (item.get("experience_id") if item.get("section") == "实习/正职" else None)
                    and norm(item.get("title", "")) in [norm(t) for t in [q["title"], *q.get("aliases", [])]]
                )
            matches = [q for q in bank["questions"] if q.get("status") != "deprecated" and _title_match(q)]
            if not matches and not allow_similar:
                dep_matches = [q for q in bank["questions"] if q.get("status") == "deprecated" and _title_match(q)]
                if dep_matches:
                    dq = dep_matches[0]
                    resolved = build_active_id_resolver(bank)(dq["id"])
                    hint = f"（已合并至活跃主卡 {resolved}），请直接关联 {resolved}" if resolved != dq["id"] else "，请改用对应活跃主卡或传 --allow-similar"
                    raise ValueError(f"题干命中已废弃题 {dq['id']}{hint}")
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
        should_count_seen = (not algorithm) and (is_personal or target.get("section") not in ("项目", "实习/正职") or cfg.get("count_project_seen_in", False))
        if matches:
            q = matches[0]
            updated = copy.deepcopy(q)
            existing_fu_keys = {normalize_question_text(_followup_q_text(x)) for x in (q.get("followups") or []) if normalize_question_text(_followup_q_text(x))}
            for field in (*answer_fields, *algorithm_fields, "topic", "priority"):
                if field in item:
                    if field == "followups" and item.get("merge_followups") is True:
                        existing = updated.get("followups") if isinstance(updated.get("followups"), list) else []
                        merged = list(existing)
                        for fu in item["followups"]:
                            fq = _followup_q_text(fu)
                            if fq and _question_text_similar(fq, updated.get("title", ""))[0]:
                                continue
                            dup_idx = next((idx for idx, prev in enumerate(merged) if fq and _question_text_similar(fq, _followup_q_text(prev))[0]), None)
                            if dup_idx is not None:
                                if should_count_seen and isinstance(merged[dup_idx], dict):
                                    _append_followup_source(merged[dup_idx], name, is_personal=is_personal)
                                continue
                            new_fu = copy.deepcopy(fu)
                            if should_count_seen and isinstance(new_fu, dict):
                                _append_followup_source(new_fu, name, is_personal=is_personal)
                            merged.append(new_fu)
                        updated["followups"] = merged
                    else:
                        updated[field] = item[field]
            if "hit_followups" in item:
                hits = item["hit_followups"]
                if not isinstance(hits, list):
                    raise ValueError(q["id"] + "：hit_followups 必须是追问标题或索引数组")
                fups = updated.get("followups") if isinstance(updated.get("followups"), list) else []
                for ref in hits:
                    fidx = _find_followup_index(fups, ref)
                    if fidx is None:
                        raise ValueError(f"{q['id']}：hit_followups 未匹配到已有追问：{ref}")
                    if should_count_seen and isinstance(fups[fidx], dict):
                        _append_followup_source(fups[fidx], name, is_personal=is_personal)
                updated["followups"] = fups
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
            added_followup_qs = {normalize_question_text(_followup_q_text(fu)) for fu in item.get("followups", []) if _followup_q_text(fu)}
            old_alias_set = set(q.get("aliases", []))
            incoming_aliases = list(item.get("aliases", []))
            if item.get("title") and item["title"] != q["title"] and normalize_question_text(item["title"]) not in added_followup_qs:
                incoming_aliases.append(item["title"])
            new_aliases = [a for a in incoming_aliases if a not in old_alias_set and normalize_question_text(a) != normalize_question_text(updated["title"])]
            if "followups" in item or new_aliases:
                _validate_question_followups_and_aliases(updated, bank, allow_similar, existing_followup_qs=existing_fu_keys, new_aliases=new_aliases)
            updated["aliases"] = list(dict.fromkeys([*q.get("aliases", []), *new_aliases]))
            q.clear(); q.update(updated)
        else:
            q = copy.deepcopy(item)
            for field in ("review", "seen_in", "archived_seen_in", "frequency_reset_at", "merge_followups", "hit_followups"):
                q.pop(field, None)
            if not allow_similar:
                dup_q = find_duplicate_question(q.get("title", ""), _question_scope(q), bank)
                if dup_q is not None:
                    dup_id, dup_kind, dup_text, dup_score = dup_q
                    raise ValueError(
                        f"新题「{q.get('title', '')}」与已有活跃题 {dup_id} 的{dup_kind}「{dup_text}」高度重合（sim={dup_score:.2f}）。"
                        f"请复用 {dup_id}（补 aliases 或 merge_followups: true）；若确认为独立考点，请显式传入 --allow-similar 重新预览并导入"
                    )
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
            _validate_question_followups_and_aliases(q, bank, allow_similar, new_aliases=q.get("aliases", []))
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
        if "jd_id" in source:
            iv_entry["jd_id"] = str(source.get("jd_id") or "").strip()
        if "previous_interview_id" in source:
            iv_entry["previous_interview_id"] = str(source.get("previous_interview_id") or "").strip()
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
    source_path = raw_source_path(name)
    in_pending = name in (previous.get("import_reviews") or {})
    same_raw_existing = source_path.exists() and source_path.read_text(encoding="utf-8") == raw
    if source_path.exists() and not same_raw_existing and not in_pending:
        raise ValueError("同一来源已有不同原文，请确认场次名称，未覆盖")
    _assert_not_duplicate_interview(raw, bank, name, source.get("company") or "", in_pending or same_raw_existing, allow_similar)
    if dry_run:
        print("预览通过，未写入文件。")
        print("preview_token:", token)
        return
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    if BANK.read_bytes() != original:
        raise ValueError("题库被另一进程修改，请重新读取后再导入")
    write_backup(ROOT / "data/backups", stamp, original, keep=15)
    previous_ids = previous.get("question_ids", [])
    if pending_path.exists() and "question_ids" not in previous:
        previous_ids = [q["id"] for q in bank["questions"]]
    source_path.parent.mkdir(parents=True, exist_ok=True)
    source_path.write_text(raw, encoding="utf-8")
    raw_rel = source_path.relative_to(ROOT).as_posix()
    raw_sha = digest(source_path.read_bytes())
    record_path = ROOT / "面经/导入记录" / (safe_source_slug(name) + ".json")
    prev_practice = 0
    if record_path.exists():
        try:
            prev_rec = read(record_path)
            if isinstance(prev_rec, dict) and isinstance(prev_rec.get("practice_count"), int):
                prev_practice = max(0, prev_rec["practice_count"])
        except Exception:
            pass
    rec_payload = {"workflow_version": 2, "source": slim_record_source(source, raw_rel, raw_sha), "new": created, "question_ids": changes, "coverage": packet["coverage"], "reviews": reviews}
    if prev_practice > 0:
        rec_payload["practice_count"] = prev_practice
    write(record_path, rec_payload, compact=True)
    remove_duplicate_records(name, record_path)
    references = {**previous.get("import_reviews", {}), name: {"path": record_path.relative_to(ROOT).as_posix(), "sha256": digest(record_path.read_bytes())}}
    lookup = {q["id"]: q for q in bank["questions"]}
    hashes = {**previous.get("question_hashes", {}), **{i: question_digest(lookup[i]) for i in changes}}
    # Write bank.json before .export-pending.json so an interrupted write never wedges pending state.
    write(BANK, bank)
    write(pending_path, {**previous, "at": stamp, "reason": "导入后待核验", "question_ids": list(dict.fromkeys([*previous_ids, *content_changes])), "topic_question_ids": list(dict.fromkeys([*previous.get("topic_question_ids", []), *topic_changes])), "memorization_question_ids": list(dict.fromkeys([*previous.get("memorization_question_ids", []), *summary_changes])), "import_reviews": references, "question_hashes": hashes})
    print("已导入并备份。核验完成后运行 finalize，再到软件刷新。")


COMPANY_FAMILIES = (
    ("腾讯", ("腾讯", "腾娱", "天美", "光子", "微信", "微众", "阅文", "tencent", "tme", "wxg", "ieg", "cdg", "csig", "teg", "pcg", "qq")),
    ("字节跳动", ("字节", "bytedance", "tiktok", "抖音", "飞书", "今日头条", "头条", "番茄小说", "火山引擎", "懂车帝", "剪映", "小荷健康", "扣子", "豆包", "lark")),
    ("阿里巴巴", ("阿里", "alibaba", "淘天", "淘宝", "天猫", "高德", "饿了么", "钉钉", "菜鸟", "夸克", "盒马", "优酷", "灵犀互娱", "飞猪", "闲鱼", "达摩院", "平头哥", "lazada")),
    ("蚂蚁集团", ("蚂蚁", "支付宝", "antgroup", "oceanbase")),
    ("美团", ("美团", "大众点评", "meituan")),
    ("百度", ("百度", "baidu")),
    ("京东", ("京东", "jdy")),
    ("快手", ("快手", "kuaishou")),
    ("拼多多", ("拼多多", "pdd", "temu")),
    ("小红书", ("小红书", "xhs", "rednote")),
    ("滴滴", ("滴滴", "didi")),
    ("华为", ("华为", "huawei", "海思")),
    ("虾皮", ("虾皮", "shopee")),
    ("携程", ("携程", "ctrip")),
    ("小米", ("小米", "xiaomi")),
    ("网易", ("网易", "netease", "雷火", "有道")),
    ("哔哩哔哩", ("哔哩哔哩", "bilibili", "b站")),
    ("蔚来", ("蔚来", "nio")),
    ("得物", ("得物", "poizon")),
    ("科大讯飞", ("科大讯飞", "讯飞")),
    ("度小满", ("度小满",)),
    ("米哈游", ("米哈游", "mihoyo")),
    ("去哪儿", ("去哪儿", "去哪旅行")),
    ("猿辅导", ("猿辅导",)),
    ("用友", ("用友",)),
    ("顺丰", ("顺丰",)),
    ("美图", ("美图",)),
    ("比亚迪", ("比亚迪", "byd")),
    ("荣耀", ("荣耀",)),
    ("金山", ("金山", "wps")),
    ("微博", ("微博", "新浪")),
    ("贝壳", ("贝壳", "链家")),
    ("微软", ("微软", "microsoft")),
    ("亚马逊", ("亚马逊", "amazon", "aws")),
    ("谷歌", ("谷歌", "google")),
    ("智谱", ("智谱", "zhipu")),
    ("月之暗面", ("月之暗面", "kimi")),
    ("DeepSeek", ("deepseek", "深度求索")),
)
COMPANY_SUFFIXES = ("股份有限公司", "有限责任公司", "科技有限公司", "科技集团", "有限公司", "集团", "公司")


def _match_company_kw(lowered, kw):
    if kw.isascii() and kw.isalnum():
        return re.search(rf"(?<![a-z0-9]){re.escape(kw)}(?![a-z0-9])", lowered) is not None
    return kw in lowered


PLATFORM_ATTRIBUTION_RE = re.compile(r"（[^）]*(?:小红书|牛客|掘金|知乎|CSDN|公众号)[^）]*）|\([^)]*(?:小红书|牛客|掘金|知乎|CSDN|公众号)[^)]*\)")
ENGINEERING_DOC_RE = re.compile(r"(?:项目事实维护|工程资料[，,、\s]*非面试|面经汇总（[^）]+）)")
COMPILATION_NAME_RE = re.compile(r"(?:高频八股|高频面试题|经典高频|面试\s*\d+\s*连问|场景设计\s*\d+\s*连|\d+\s*高频题|问答-\d+-问|高频-\d+-问|编程-\d+-问|为什么这么快|事务与锁|vs\s*专业消息队列|场景合集|校招面经\d*\s*合集)")
RAW_Q_PREFIX_RE = re.compile(r"^(?:#{2,4}\s*)?(?:(?:\d{1,2}|[①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳])[\.、\)\s]\s*|[-*•]\s+)")


def normalize_company(raw_company, name=""):
    cleaned_raw = PLATFORM_ATTRIBUTION_RE.sub("", str(raw_company or ""))
    cleaned_name = PLATFORM_ATTRIBUTION_RE.sub("", str(name or ""))
    combined = f"{cleaned_raw} {cleaned_name}".casefold()
    for canon, keywords in COMPANY_FAMILIES:
        if any(_match_company_kw(combined, kw) for kw in keywords):
            return canon
    cleaned = str(raw_company or "").strip()
    for suffix in COMPANY_SUFFIXES:
        if cleaned.endswith(suffix) and len(cleaned) > len(suffix):
            cleaned = cleaned[:-len(suffix)].strip()
            break
    if cleaned and cleaned not in ("未知", "未知公司", "某公司", "某厂", "待补充", "其他"):
        return cleaned
    return "其他"


def _norm_session_key(name):
    s = re.sub(r"^(\d{4})[\s\-]?(\d{2})[\s\-]?(\d{2})[\s\-]+(?:\1[\s\-]?\2[\s\-]?\3[\s\-]+)?", r"\1\2\3", str(name or "").strip())
    return re.sub(r"[\s\-_—–·()（）【】\[\]+/,，。:：]+", "", s).casefold()


def _extract_date_str(text):
    m = re.search(r"(\d{4})[-.\s](\d{2})(?:[-.\s](\d{2}))?", str(text or ""))
    if m:
        return f"{m.group(1)}-{m.group(2)}" + (f"-{m.group(3)}" if m.group(3) else "")
    m2 = re.search(r"\b(20\d{2})(\d{2})(\d{2})\b", str(text or ""))
    if m2:
        return f"{m2.group(1)}-{m2.group(2)}-{m2.group(3)}"
    return ""


def _classify_session_kind(name, raw_text="", source_kind="", is_personal=False):
    if is_personal or source_kind == "personal":
        return "personal"
    if ENGINEERING_DOC_RE.search(name or ""):
        return "engineering_doc"
    if source_kind == "compilation" or COMPILATION_NAME_RE.search(name or ""):
        return "compilation"
    return "interview"


def build_active_id_resolver(bank):
    dep_map = {}
    lookup = {q["id"]: q for q in bank.get("questions", [])}
    for q in bank.get("questions", []):
        if str(q.get("status", "")).lower() == "deprecated":
            m = re.search(r"并入\s+([A-Z][A-Z0-9]*-\d+)", str(q.get("deprecated_reason") or ""))
            if m:
                dep_map[q["id"]] = m.group(1)

    def resolve(qid):
        cur, seen = qid, set()
        while cur in dep_map and cur not in seen:
            seen.add(cur)
            cur = dep_map[cur]
        return cur if cur in lookup else qid

    return resolve


def extract_questions_from_raw(raw_text):
    items = []
    for line in (raw_text or "").splitlines():
        s = line.strip()
        if not s or s.startswith(">") or s.startswith("# "):
            continue
        if RAW_Q_PREFIX_RE.match(s) and len(s) >= 5:
            cleaned = RAW_Q_PREFIX_RE.sub("", s).strip()
            if cleaned and not cleaned.startswith("来源："):
                items.append({"text": cleaned, "linked_question_ids": []})
    return items


def _strip_title_key(name):
    s = re.sub(r"^[#>\s]+", "", str(name or "").strip())
    s = re.sub(r"^(?:20\d{2}[\s\-./]?\d{2}[\s\-./]?\d{2}|1?\d\.\d{1,2})\s*", "", s)
    s = re.sub(r"(?:面经|凉经|（[^）]*）|\([^)]*\))", "", s)
    return re.sub(r"[\s\-_—–·+/，。:：]+", "", s).casefold()


def _build_bank_seen_index(bank, resolve):
    by_exact, by_norm, by_title = {}, {}, {}
    for q in bank.get("questions", []):
        if q.get("section") == "算法":
            continue
        qid = resolve(q["id"])
        for s in (q.get("seen_in") or []) + (q.get("personal_seen_in") or []):
            if not isinstance(s, str) or not s.strip():
                continue
            name = s.strip()
            by_exact.setdefault(name, []).append(qid)
            nk = _norm_session_key(name)
            if nk and nk not in by_norm:
                by_norm[nk] = name
            tk = _strip_title_key(name)
            if tk:
                by_title.setdefault(tk, set()).add(name)
    for k in by_exact:
        by_exact[k] = list(dict.fromkeys(by_exact[k]))
    unique_title = {k: next(iter(v)) for k, v in by_title.items() if len(v) == 1}
    return by_exact, by_norm, unique_title


def collect_complete_interviews(bank, include_personal=True, include_non_interviews=False, include_compilations=True):
    resolve = build_active_id_resolver(bank)
    seen_exact, seen_norm, seen_title = _build_bank_seen_index(bank, resolve)
    sessions = {}  # norm_text_hash -> session dict
    seen_norms = []

    def add_session(entry):
        raw = (entry.get("raw_text") or "").strip()
        if not raw:
            return
        compact = re.sub(r"\s+", " ", raw).casefold()
        if any(m.casefold() in compact for m in RAW_STUB_PATTERNS):
            return
        kind = entry.get("kind") or _classify_session_kind(entry.get("name"), raw, "", bool(entry.get("is_personal")))
        if kind == "engineering_doc" and not include_non_interviews:
            return
        if kind == "compilation" and not include_compilations:
            return
        name = entry["name"]
        first_line = next((ln.strip() for ln in raw.splitlines() if ln.strip()), "")
        bank_name = (
            name if name in seen_exact
            else seen_norm.get(_norm_session_key(name), "")
            or seen_title.get(_strip_title_key(name), "")
            or seen_title.get(_strip_title_key(first_line), "")
        )
        if bank_name and entry.get("_prefer_bank_name"):
            name = bank_name
        linked_ids = list(dict.fromkeys(entry.get("linked_question_ids") or []))
        if not linked_ids and bank_name:
            linked_ids = list(seen_exact.get(bank_name, []))
        comp_raw = str(entry.get("company_raw") or "").strip()
        comp_fam = entry.get("company") or normalize_company(comp_raw, name)
        enriched = {
            "schema_version": 2,
            "name": name,
            "company": comp_fam,
            "company_family": comp_fam,
            "company_raw": comp_raw,
            "interview_date": str(entry.get("interview_date") or "").strip() or _extract_date_str(name),
            "post_time": str(entry.get("post_time") or "").strip(),
            "round": str(entry.get("round") or "").strip(),
            "role": str(entry.get("role") or "").strip(),
            "result": str(entry.get("result") or "").strip(),
            "notes": str(entry.get("notes") or "").strip(),
            "kind": kind,
            "is_personal": bool(entry.get("is_personal")),
            "project_interview_ids": list(entry.get("project_interview_ids") or []),
            "experience_interview_ids": list(entry.get("experience_interview_ids") or []),
            "bank_seen_in_name": bank_name,
            "raw_file": str(entry.get("raw_file") or "").strip(),
            "raw_sha256": digest(raw.encode("utf-8")),
            "raw_char_count": len(raw),
            "record_file": str(entry.get("record_file") or "").strip(),
            "record_version": int(entry.get("record_version") or 0),
            "raw_text": raw,
            "questions": entry.get("questions") or [],
            "linked_question_ids": linked_ids,
        }
        nt = re.sub(r"\s+", "", raw)
        h = interview_body_fingerprint(raw, comp_fam)
        prev = sessions.get(h)
        score = (2 if enriched["is_personal"] else 0, 1 if entry.get("has_structured_questions") else 0, 1 if enriched["record_version"] >= 2 else 0, len(raw))
        if prev is None or score > prev["_score"]:
            enriched["_score"] = score
            sessions[h] = enriched
            seen_norms.append(nt)

    if include_personal:
        for pi in bank.get("personal_interviews") or []:
            if not isinstance(pi, dict):
                continue
            name = str(pi.get("source_name") or pi.get("name") or f"{pi.get('date','')} {pi.get('company','')} {pi.get('round','')}".strip()).strip()
            raw = str(pi.get("raw_text") or "").strip()
            if not raw and name:
                sp = raw_source_path(name)
                raw = sp.read_text(encoding="utf-8").strip() if sp.exists() else ""
            if not raw:
                continue
            qs, all_ids = [], []
            for it in pi.get("items") or []:
                lids = list(dict.fromkeys(resolve(x) for x in (it.get("linked_question_ids") or ([it["question_id"]] if it.get("question_id") else []))))
                all_ids.extend(lids)
                fups = []
                for f in (it.get("followups") or []):
                    if isinstance(f, str) and f.strip():
                        fups.append({"q": f.strip()})
                    elif isinstance(f, dict) and str(f.get("q") or "").strip():
                        fo = {"q": str(f["q"]).strip()}
                        if str(f.get("a") or "").strip():
                            fo["a"] = str(f["a"]).strip()
                        fups.append(fo)
                qs.append({"text": str(it.get("raw_question") or "").strip(), **({"followups": fups} if fups else {}), "linked_question_ids": lids, **({"note": it["note"]} if it.get("note") else {})})
            sp = raw_source_path(name)
            add_session({
                "name": name, "company": normalize_company(pi.get("company"), name), "company_raw": str(pi.get("company") or "").strip(),
                "round": str(pi.get("round") or "").strip(), "role": str(pi.get("role") or "").strip(),
                "interview_date": str(pi.get("date") or pi.get("interview_date") or "").strip(),
                "result": str(pi.get("result") or "").strip(), "notes": str(pi.get("notes") or "").strip(),
                "kind": "personal", "is_personal": True,
                "project_interview_ids": list(pi.get("project_ids") or []),
                "experience_interview_ids": list(pi.get("experience_ids") or []),
                "raw_file": sp.relative_to(ROOT).as_posix() if sp.exists() else "", "record_version": 2,
                "raw_text": raw, "questions": qs, "linked_question_ids": list(dict.fromkeys(all_ids)), "has_structured_questions": bool(qs),
            })

    rec_dir = ROOT / "面经/导入记录"
    by_name = {}
    if rec_dir.exists():
        for rf in sorted(rec_dir.glob("*.json")):
            try:
                rec = read(rf)
            except Exception:
                continue
            src = rec.get("source") if isinstance(rec, dict) else None
            if not isinstance(src, dict) or not src.get("name"):
                continue
            if src.get("is_personal") and not include_personal:
                continue
            try:
                raw = resolve_record_raw_text(rec).strip()
            except ValueError:
                continue
            if not raw:
                continue
            name = str(src["name"]).strip()
            has_cov = bool(rec.get("coverage"))
            prev = by_name.get(name)
            if prev is None or (has_cov and not prev[0]) or (has_cov == prev[0]):
                by_name[name] = (has_cov, rec, src, raw, rf.relative_to(ROOT).as_posix())
    for _, rec, src, raw, rec_rel in by_name.values():
        name = str(src["name"]).strip()
        rev_qids = [r.get("question_id") for r in (rec.get("reviews") or []) if isinstance(r, dict) and r.get("question_id")]
        qs, all_ids = [], []
        for cov in rec.get("coverage") or []:
            if not isinstance(cov, dict) or not str(cov.get("text") or "").strip():
                continue
            idxs = [i for i in (cov.get("question_indexes") or []) if isinstance(i, int) and 0 <= i < len(rev_qids)]
            lids = list(dict.fromkeys(resolve(rev_qids[i]) for i in idxs))
            all_ids.extend(lids)
            item = {"text": str(cov["text"]).strip(), "linked_question_ids": lids}
            if cov.get("skipped"):
                item["skipped"] = True
            if cov.get("reason"):
                item["reason"] = str(cov["reason"]).strip()
            qs.append(item)
        if not all_ids:
            all_ids = list(dict.fromkeys(resolve(x) for x in (rec.get("question_ids") or []) if isinstance(x, str)))
        if not qs:
            qs = extract_questions_from_raw(raw)
        sp = raw_source_path(name)
        raw_rel = str(src.get("raw_file") or (sp.relative_to(ROOT).as_posix() if sp.exists() else ""))
        pids = list(src.get("project_interview_ids") or ([src["project_interview_id"]] if src.get("project_interview_id") else []))
        eids = list(src.get("experience_interview_ids") or ([src["experience_interview_id"]] if src.get("experience_interview_id") else []))
        comp_raw = str(src.get("company") or "").strip()
        add_session({
            "name": name, "company": normalize_company(comp_raw, name), "company_raw": comp_raw,
            "round": str(src.get("round") or "").strip(), "role": str(src.get("role") or "").strip(),
            "interview_date": str(src.get("interview_date") or src.get("date") or "").strip(),
            "post_time": str(src.get("post_time") or "").strip(),
            "result": str(src.get("result") or "").strip(), "notes": str(src.get("notes") or "").strip(),
            "kind": _classify_session_kind(name, raw, str(src.get("kind") or "").strip(), bool(src.get("is_personal"))),
            "is_personal": bool(src.get("is_personal")),
            "project_interview_ids": pids, "experience_interview_ids": eids,
            "raw_file": raw_rel, "record_file": rec_rel, "record_version": int(rec.get("workflow_version") or 2),
            "raw_text": raw, "questions": qs, "linked_question_ids": list(dict.fromkeys(all_ids)), "has_structured_questions": bool(rec.get("coverage")),
        })

    raw_dir = ROOT / "面经/原文"
    if raw_dir.exists():
        for f in sorted(raw_dir.rglob("*")):
            if not f.is_file() or f.suffix.lower() not in (".md", ".txt") or f.name == ".DS_Store":
                continue
            raw = f.read_text(encoding="utf-8", errors="ignore").strip()
            if len(raw) < 30:
                continue
            nt = re.sub(r"\s+", "", raw)
            mid = nt[min(40, len(nt) // 4):min(120, len(nt))]
            if len(mid) >= 25 and any(mid in existing for existing in seen_norms):
                continue
            rel_name = f.parent.name if f.stem in ("原文", "面经") and f.parent != raw_dir else f.stem
            comp = normalize_company("", rel_name + " " + raw[:80])
            if interview_body_fingerprint(raw, comp) in sessions:
                continue
            add_session({
                "name": rel_name, "_prefer_bank_name": True, "company": comp, "company_raw": "",
                "round": "", "role": "", "interview_date": _extract_date_str(rel_name),
                "kind": _classify_session_kind(rel_name, raw), "is_personal": False,
                "raw_file": f.relative_to(ROOT).as_posix(), "record_version": 0,
                "raw_text": raw, "questions": extract_questions_from_raw(raw), "linked_question_ids": [], "has_structured_questions": False,
            })

    out = []
    for entry in sessions.values():
        entry.pop("_score", None)
        entry.pop("has_structured_questions", None)
        out.append(entry)
    out.sort(key=lambda x: (x["interview_date"] or "0000", x["name"]), reverse=True)
    return out


def load_company_order():
    return [name for name, _ in COMPANY_FAMILIES]


def _find_missing_raw_sessions(bank, all_sessions, shareable=False):
    resolve = build_active_id_resolver(bank)
    seen_exact, _, _ = _build_bank_seen_index(bank, resolve)
    lookup = {q["id"]: q for q in bank.get("questions", [])}
    covered = set()
    for s in all_sessions:
        if s.get("bank_seen_in_name"):
            covered.add(s["bank_seen_in_name"])
        covered.add(s["name"])
    covered_norm = {_norm_session_key(x) for x in covered}
    missing = []
    for sname in sorted(seen_exact.keys()):
        if sname in covered or _norm_session_key(sname) in covered_norm:
            continue
        qids = seen_exact[sname]
        missing.append({
            "seen_in_name": sname,
            "company": normalize_company("", sname),
            "linked_question_ids": [] if shareable else qids,
            "linked_question_titles": [lookup[qid]["title"] for qid in qids if qid in lookup],
            "reason": "未找到完整原文（仅存历史占位摘要或无原始文本记录）",
        })
    return missing


def export_interviews(
    bank, out_dir, fmt="both", company_filter=None, include_personal=True,
    with_answers=False, include_non_interviews=False, include_compilations=True, shareable=False,
):
    if shareable:
        include_personal = False
        include_non_interviews = False
        include_compilations = False
    all_sessions = collect_complete_interviews(
        bank, include_personal=True, include_non_interviews=True, include_compilations=True,
    )
    sessions = [
        s for s in all_sessions
        if (include_personal or not s["is_personal"])
        and (include_non_interviews or s["kind"] != "engineering_doc")
        and (include_compilations or s["kind"] != "compilation")
    ]
    if company_filter:
        target_company = normalize_company(company_filter, company_filter)
        sessions = [s for s in sessions if s["company"].casefold() in (company_filter.strip().casefold(), target_company.casefold())]
    grouped = {}
    for s in sessions:
        grouped.setdefault(s["company"], []).append(s)
    preferred = load_company_order()
    pref_idx = {name: idx for idx, name in enumerate(preferred)}
    companies = sorted(
        grouped.keys(),
        key=lambda c: (1 if c == "其他" else 0, 0 if c in pref_idx else 1, pref_idx.get(c, 10**6), -len(grouped[c]), c),
    )
    lookup = {q["id"]: q for q in bank.get("questions", [])}
    out_root = Path(out_dir)
    comp_dir = out_root / "by-company"
    comp_dir.mkdir(parents=True, exist_ok=True)
    written_files = set()
    index_companies, all_enriched = [], []
    for comp in companies:
        items = grouped[comp]
        safe_comp = safe_source_slug(comp)
        enriched = []
        for s in items:
            row = dict(s)
            if with_answers:
                linked_out = []
                for qid in s["linked_question_ids"]:
                    if qid not in lookup:
                        continue
                    ans = lookup[qid].get("answer", "")
                    if shareable:
                        ans = _strip_legacy_linkage_paragraphs(ans)
                    linked_out.append({"id": qid, "title": lookup[qid]["title"], "topic": lookup[qid].get("topic", ""), "answer": ans})
                row["linked_questions"] = linked_out
            enriched.append(row)
            all_enriched.append(row)
        if fmt in ("both", "json"):
            jf = comp_dir / f"{safe_comp}.json"
            write(jf, {"schema_version": 2, "company": comp, "count": len(enriched), "interviews": enriched}, compact=False)
            written_files.add(jf.name)
        if fmt in ("both", "md"):
            lines = [f"# {comp} 完整面经合集（共 {len(enriched)} 场）\n"]
            for idx, s in enumerate(enriched, 1):
                comp_label = s["company_raw"] if s["company_raw"] and s["company_raw"] != comp else ""
                meta_parts = [s["interview_date"] or "日期未知", comp_label, s["role"], s["round"], s["result"], "个人面经" if s["is_personal"] else ""]
                meta = " · ".join(x for x in meta_parts if x)
                lines.append(f"## {idx}. {s['name']}")
                if shareable:
                    lines.append(f"- 信息：{meta}\n")
                else:
                    lines.append(f"- 信息：{meta} | 关联题号：{', '.join(s['linked_question_ids']) or '无'}\n")
                if s["questions"]:
                    lines.append("### 原始问题清单")
                    for qi, qitem in enumerate(s["questions"], 1):
                        suffix = ""
                        if not shareable:
                            suffix = f"（关联：`{', '.join(qitem['linked_question_ids'])}`）" if qitem.get("linked_question_ids") else ("（跳过：" + qitem.get("reason", "") + "）" if qitem.get("skipped") else "")
                        lines.append(f"{qi}. {qitem['text']}{suffix}")
                    lines.append("")
                lines.append("### 完整原文\n")
                lines.append(s["raw_text"] + "\n")
                if with_answers and s.get("linked_questions"):
                    lines.append("### 关联题库参考答案\n")
                    for lq in s["linked_questions"]:
                        heading = lq["title"] if shareable else f"{lq['id']} {lq['title']}"
                        lines.append(f"#### {heading}\n\n{lq['answer']}\n")
            mf = comp_dir / f"{safe_comp}.md"
            mf.write_text("\n".join(lines), encoding="utf-8")
            written_files.add(mf.name)
        index_companies.append({
            "company": comp, "count": len(items),
            "json_file": f"by-company/{safe_comp}.json" if fmt in ("both", "json") else None,
            "md_file": f"by-company/{safe_comp}.md" if fmt in ("both", "md") else None,
            "interviews": [
                {"name": s["name"], "company_raw": s["company_raw"], "interview_date": s["interview_date"], "round": s["round"], "role": s["role"], "kind": s["kind"], "is_personal": s["is_personal"], "question_count": len(s["questions"]), "raw_char_count": s["raw_char_count"], "raw_sha256": s["raw_sha256"], "linked_question_ids": [] if shareable else s["linked_question_ids"], "raw_file": s["raw_file"]}
                for s in items
            ],
        })
    if not company_filter:
        for old in comp_dir.iterdir():
            if old.is_file() and old.suffix in (".json", ".md") and old.name not in written_files:
                old.unlink(missing_ok=True)
    if fmt in ("both", "json"):
        jsonl_lines = [json.dumps(row, ensure_ascii=False) for row in all_enriched]
        (out_root / "interviews.jsonl").write_text("\n".join(jsonl_lines) + ("\n" if jsonl_lines else ""), encoding="utf-8")
    kind_counts = {}
    for s in sessions:
        kind_counts[s["kind"]] = kind_counts.get(s["kind"], 0) + 1
    missing_raw = [] if company_filter else _find_missing_raw_sessions(bank, all_sessions, shareable=shareable)
    write(out_root / "index.json", {
        "schema_version": 2,
        "generated_at": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "mode": "shareable" if shareable else "full",
        "total_interviews": len(sessions),
        "total_companies": len(index_companies),
        "kind_counts": kind_counts,
        "jsonl_file": "interviews.jsonl" if fmt in ("both", "json") else None,
        "missing_raw_count": len(missing_raw),
        "missing_raw_sessions": missing_raw,
        "companies": index_companies,
    })
    print(f"已导出 {len(sessions)} 场完整面经（{len(index_companies)} 家公司，缺原文历史场次 {len(missing_raw)} 场）至 {out_root}")


def dir_bytes(path):
    if not path.exists():
        return 0
    return sum(p.stat().st_size for p in path.rglob("*") if p.is_file())


def compact_storage(dry_run=False, keep_backups=15, clean_staging=False):
    pending = ROOT / "data/.export-pending.json"
    if pending.exists():
        raise ValueError("当前存在未完成的 data/.export-pending.json，请先运行 finalize 或 rollback-pending 再压缩存储")
    rec_dir = ROOT / "面经/导入记录"
    raw_dir = ROOT / "面经/原文"
    bak_dir = ROOT / "data/backups"
    stg_dir = ROOT / "面经/待导入"
    before = {"records": dir_bytes(rec_dir), "backups": dir_bytes(bak_dir), "staging": dir_bytes(stg_dir)}

    # 1. Deduplicate v2 import records by source.name & externalize raw_text -> 面经/原文/<safe>.md
    groups = {}
    if rec_dir.exists():
        for rf in sorted(rec_dir.glob("*.json")):
            try:
                data = read(rf)
            except Exception:
                continue
            src = data.get("source") if isinstance(data, dict) else None
            if not isinstance(src, dict) or not str(src.get("name") or "").strip():
                continue
            name = str(src["name"]).strip()
            groups.setdefault(name, []).append((rf, data, src))

    rec_deduped, raw_synced, rec_slimmed = 0, 0, 0
    seen_body_fps, dup_body_pairs = {}, []
    for name, entries in groups.items():
        best_rf, best_data, best_src = None, None, None
        best_score = (-1, -1, "")
        for rf, data, src in entries:
            try:
                rt = resolve_record_raw_text(data).strip()
            except ValueError:
                rt = str(src.get("raw_text") or "").strip()
            score = (1 if data.get("coverage") else 0, 1 if rt else 0, rf.name)
            if score > best_score:
                best_score = score
                best_rf, best_data, best_src = rf, data, src
        try:
            raw = resolve_record_raw_text(best_data)
        except ValueError:
            raw = str(best_src.get("raw_text") or "")
        sp = raw_source_path(name)
        canonical_rec = rec_dir / (safe_source_slug(name) + ".json")
        if raw.strip():
            body_text = "".join(normalize_interview_lines(raw, normalize_company(best_src.get("company"), name)))
            if len(body_text) >= 20:
                bfp = digest(body_text.encode("utf-8"))[:16]
                if bfp in seen_body_fps:
                    dup_body_pairs.append((name, seen_body_fps[bfp]))
                else:
                    seen_body_fps[bfp] = name
            raw_bytes = raw.encode("utf-8")
            raw_sha = digest(raw_bytes)
            if not sp.exists():
                raw_synced += 1
                if not dry_run:
                    sp.parent.mkdir(parents=True, exist_ok=True)
                    sp.write_bytes(raw_bytes)
            else:
                existing_raw = sp.read_text(encoding="utf-8", errors="ignore")
                existing_compact = re.sub(r"\s+", " ", existing_raw).casefold()
                if len(raw.strip()) > len(existing_raw.strip()) or any(m.casefold() in existing_compact for m in RAW_STUB_PATTERNS):
                    raw_synced += 1
                    if not dry_run:
                        sp.write_bytes(raw_bytes)
                else:
                    raw_sha = digest(sp.read_bytes())
            raw_rel = sp.relative_to(ROOT).as_posix()
            new_data = {**best_data, "source": slim_record_source(best_src, raw_rel, raw_sha)}
            max_practice = max((int(d.get("practice_count") or 0) for _, d, _ in entries if isinstance(d, dict)), default=0)
            if max_practice > 0:
                new_data["practice_count"] = max_practice
            if "raw_text" in best_src or best_rf.resolve() != canonical_rec.resolve() or len(entries) > 1:
                rec_slimmed += 1
                if not dry_run:
                    write(canonical_rec, new_data, compact=True)
                    for rf, _, _ in entries:
                        if rf.resolve() != canonical_rec.resolve():
                            rf.unlink(missing_ok=True)
                            rec_deduped += 1
                else:
                    rec_deduped += sum(1 for rf, _, _ in entries if rf.resolve() != canonical_rec.resolve())

    # 2. Compress uncompressed backups to .json.gz and prune
    bak_compressed = 0
    if bak_dir.exists():
        for bf in sorted(bak_dir.glob("*.json")):
            if bf.is_file():
                bak_compressed += 1
                if not dry_run:
                    st = bf.stat()
                    gz_path = bf.with_name(bf.name + ".gz")
                    with tempfile.NamedTemporaryFile(mode="wb", dir=bak_dir, delete=False) as tmp:
                        with gzip.GzipFile(filename=bf.name, mode="wb", fileobj=tmp, compresslevel=6, mtime=int(st.st_mtime)) as gz:
                            gz.write(bf.read_bytes())
                        tmp_path = Path(tmp.name)
                    try:
                        os.replace(tmp_path, gz_path)
                        os.utime(gz_path, (st.st_atime, st.st_mtime))
                        bf.unlink(missing_ok=True)
                    finally:
                        tmp_path.unlink(missing_ok=True)
        if not dry_run:
            prune_backups(bak_dir, keep=keep_backups)

    # 3. Optional staging cleanup (only packets whose source.name is already archived in 导入记录)
    staging_removed = 0
    if clean_staging and stg_dir.exists():
        archived_names = set(groups.keys())
        for sf in sorted(stg_dir.glob("*.json")):
            try:
                sd = read(sf)
            except Exception:
                continue
            ssrc = sd.get("source") if isinstance(sd, dict) else None
            sname = str(ssrc.get("name") or "").strip() if isinstance(ssrc, dict) else ""
            if sname and sname in archived_names:
                staging_removed += 1
                if not dry_run:
                    sf.unlink(missing_ok=True)

    img_bytes = sum(p.stat().st_size for p in raw_dir.rglob("*") if p.is_file() and p.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp", ".pdf")) if raw_dir.exists() else 0
    after = {"records": dir_bytes(rec_dir), "backups": dir_bytes(bak_dir), "staging": dir_bytes(stg_dir)}
    prefix = "[DRY-RUN] " if dry_run else ""
    print(f"{prefix}导入记录归并：{len(groups)} 场，去重冗余副本 {rec_deduped} 份，瘦身外置原文 {rec_slimmed} 份，补齐原文 {raw_synced} 份")
    print(f"{prefix}备份压缩：{bak_compressed} 份转为 .json.gz（保留最近 {keep_backups} 份）；待导入清理：{staging_removed} 份")
    if not dry_run:
        saved = (before["records"] + before["backups"] + before["staging"]) - (after["records"] + after["backups"] + after["staging"])
        print(f"空间变化：导入记录 {before['records']/1024/1024:.2f}MB → {after['records']/1024/1024:.2f}MB，备份 {before['backups']/1024/1024:.2f}MB → {after['backups']/1024/1024:.2f}MB，累计释放 {saved/1024/1024:.2f}MB")
    if dup_body_pairs:
        sample = "；".join(f"「{a}」≈「{b}」" for a, b in dup_body_pairs[:3])
        print(f"提示：检测到 {len(dup_body_pairs)} 组不同场次名但正文一致的导入记录（如 {sample}），请按需核对合并。")
    if img_bytes:
        print(f"提示：面经/原文/ 中另有 {img_bytes/1024/1024:.2f}MB 历史图片/PDF（未自动删除，可按需手动归档）。")


_LEGACY_LINKAGE_PARA_RE = re.compile(
    r"^(?:\*\*|###?\s*)?(?P<label>项目实战联动|项目联动|实习/正职实战联动|实习实战联动|正职实战联动|经历实战联动|实习/正职联动|经历联动)"
    r"(?:[（(](?P<name>[^）)\n]+)[）)])?(?:\*\*)?[：:]\s*(?P<body>.+)$",
    re.S,
)


def _strip_legacy_linkage_paragraphs(answer):
    if not answer:
        return answer
    kept = [p for p in answer.split("\n\n") if not _LEGACY_LINKAGE_PARA_RE.match(p.strip())]
    return "\n\n".join(kept).strip()


def _extract_oral_hook(mem, entity_name):
    mem = (mem or "").strip()
    if not mem or not entity_name or len(entity_name) < 2 or entity_name not in mem:
        return mem, ""
    paras = mem.split("\n\n")
    last = paras[-1].strip()
    if entity_name not in last:
        return mem, ""
    sents = [s.strip() for s in re.findall(r"[^。！？!?]+[。！？!?]*", last) if s.strip()]
    if not sents or entity_name not in sents[-1]:
        return mem, ""
    hook = sents.pop()
    rest_last = "".join(sents).strip()
    if rest_last:
        paras[-1] = rest_last
        return "\n\n".join(paras).strip(), hook
    if len(paras) > 1:
        return "\n\n".join(paras[:-1]).strip(), hook
    return mem, ""


def migrate_practice_links(bank, dry_run=False):
    proj_by_name = {str(p.get("name", "")).strip(): p for p in bank.get("projects", []) if p.get("name")}
    exp_by_name = {str(e.get("name", "")).strip(): e for e in bank.get("experiences", []) if e.get("name")}
    prefixes = {str(x.get("prefix", "")).strip() for x in (bank.get("projects", []) + bank.get("experiences", [])) if x.get("prefix")}
    qid_re = re.compile(r"\b(?:" + "|".join(re.escape(p) for p in sorted(prefixes)) + r")-\d{2,4}\b") if prefixes else None

    migrated_q, extracted_links, extracted_hooks = 0, 0, 0
    for q in bank.get("questions", []):
        if q.get("status") == "deprecated" or q.get("section") not in ("八股", "业务") or q.get("practice_links"):
            continue
        ans = q.get("answer") or ""
        paras = ans.split("\n\n")
        kept_paras, new_links = [], []
        mem = q.get("memorization_answer") or ""
        for p in paras:
            m = _LEGACY_LINKAGE_PARA_RE.match(p.strip())
            if not m:
                kept_paras.append(p)
                continue
            label = m.group("label")
            name = (m.group("name") or "").strip()
            body = m.group("body").strip()
            kind = "experience" if any(k in label for k in ("实习", "正职", "经历")) else "project"
            ent = (exp_by_name if kind == "experience" else proj_by_name).get(name)
            if ent is None and name:
                pool = exp_by_name if kind == "experience" else proj_by_name
                ent = next((v for k, v in pool.items() if k in name or name in k), None)
            pl = {"kind": kind, "content": body}
            if ent and ent.get("id"):
                pl["entity_id"] = ent["id"]
                pl["entity_name"] = ent.get("name") or name
            elif name:
                pl["entity_name"] = name
            if qid_re:
                qids = list(dict.fromkeys(qid_re.findall(body)))
                if qids:
                    pl["question_ids"] = qids
            match_name = pl.get("entity_name") or name
            if match_name:
                next_mem, hook = _extract_oral_hook(mem, match_name)
                if hook:
                    mem = next_mem
                    pl["oral_hook"] = hook
                    extracted_hooks += 1
            new_links.append(pl)
        if not new_links:
            continue
        migrated_q += 1
        extracted_links += len(new_links)
        q["answer"] = "\n\n".join(kept_paras).strip()
        if mem != (q.get("memorization_answer") or ""):
            q["memorization_answer"] = mem
        q["practice_links"] = new_links
        linked_proj = sorted({pl["entity_id"] for pl in new_links if pl["kind"] == "project" and pl.get("entity_id")})
        linked_exp = sorted({pl["entity_id"] for pl in new_links if pl["kind"] == "experience" and pl.get("entity_id")})
        if linked_proj:
            q["linked_project_ids"] = linked_proj
        if linked_exp:
            q["linked_experience_ids"] = linked_exp

    validate(bank)
    prefix = "[DRY-RUN] " if dry_run else ""
    if not dry_run and migrated_q > 0:
        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S") + "-migrate-practice-links"
        write_backup(ROOT / "data/backups", stamp, BANK.read_bytes())
        write(BANK, bank)
    print(f"{prefix}实战联动结构化迁移完成：处理 {migrated_q} 道八股，拆分 {extracted_links} 条 practice_links、{extracted_hooks} 条口述实战收口（oral_hook）。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    search = commands.add_parser("search"); search.add_argument("keyword")
    imp = commands.add_parser("import"); imp.add_argument("packet", type=Path); imp.add_argument("--dry-run", action="store_true"); imp.add_argument("--preview-token"); imp.add_argument("--project-interview", action="append", metavar="PROJECT_ID"); imp.add_argument("--experience-interview", action="append", metavar="EXPERIENCE_ID"); imp.add_argument("--personal", action="store_true"); imp.add_argument("--allow-similar", action="store_true")
    val = commands.add_parser("validate"); val.add_argument("--check-doc-coverage", action="store_true")
    commands.add_parser("finalize"); commands.add_parser("rollback-pending")
    exp = commands.add_parser("export-interviews")
    exp.add_argument("--out", type=Path, default=ROOT / "面经/导出")
    exp.add_argument("--format", choices=("both", "md", "json"), default="both")
    exp.add_argument("--company")
    exp.add_argument("--no-personal", action="store_true")
    exp.add_argument("--with-answers", action="store_true")
    exp.add_argument("--include-non-interviews", action="store_true")
    exp.add_argument("--no-compilations", action="store_true")
    exp.add_argument("--shareable", action="store_true")
    cmp = commands.add_parser("compact-storage")
    cmp.add_argument("--dry-run", action="store_true")
    cmp.add_argument("--keep-backups", type=int, default=15)
    cmp.add_argument("--clean-staging", action="store_true")
    mig = commands.add_parser("migrate-practice-links")
    mig.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.command in ("finalize", "rollback-pending") or (args.command in ("import", "compact-storage", "migrate-practice-links") and not args.dry_run):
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
        import_packet(args.packet, args.dry_run, args.preview_token, args.project_interview, args.personal, args.experience_interview, allow_similar=args.allow_similar)
    elif args.command == "export-interviews":
        export_interviews(
            bank, args.out, fmt=args.format, company_filter=args.company,
            include_personal=not args.no_personal, with_answers=args.with_answers,
            include_non_interviews=args.include_non_interviews,
            include_compilations=not args.no_compilations, shareable=args.shareable,
        )
    elif args.command == "compact-storage":
        compact_storage(dry_run=args.dry_run, keep_backups=args.keep_backups, clean_staging=args.clean_staging)
    elif args.command == "migrate-practice-links":
        migrate_practice_links(bank, dry_run=args.dry_run)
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
        raw_imgs = find_raw_dir_images()
        if raw_imgs:
            print(f"⚠️ 面经/原文/ 下仍有 {len(raw_imgs)} 个未转为纯文本的图片/PDF（如 {raw_imgs[0]}），请完整转写为 Markdown 原文后再移除原图。")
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
