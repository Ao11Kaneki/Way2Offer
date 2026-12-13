#!/usr/bin/env python3
"""Install the import workflow without touching personal interview data."""
import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import shutil
import tempfile


TEMPLATES = Path(__file__).resolve().parents[1] / "Sources/Way2Offer/Resources/InterviewAgent"
SKILL = ".agents/skills/way2offer-import"
BOOTSTRAP_SKILL = ".agents/skills/way2offer-project-bootstrap"
EXPERIENCE_BOOTSTRAP_SKILL = ".agents/skills/way2offer-experience-bootstrap"


def template_files():
    result = []
    for path in sorted(TEMPLATES.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(TEMPLATES).as_posix()
        if "__pycache__" in relative.split("/") or relative.endswith(".pyc") or path.name == ".DS_Store":
            continue
        if relative.startswith(("data/", "练习记录/", "面经/")):
            continue
        result.append(relative)
    return result


FILES = template_files()


def is_way2offer_copied_skill(path: Path, skill_name: str) -> bool:
    skill_md = path / "SKILL.md"
    if not path.is_dir() or path.is_symlink() or not skill_md.is_file():
        return False
    try:
        head = skill_md.read_text(encoding="utf-8", errors="ignore")[:500]
    except OSError:
        return False
    return f"name: {skill_name}" in head


def uninstall(library, skills_dirs):
    library = library.expanduser().resolve()
    skill_names = ("way2offer-import", "way2offer-project-bootstrap", "way2offer-experience-bootstrap")
    removed = 0
    for base in skills_dirs:
        for skill_name in skill_names:
            link = base.expanduser().absolute() / skill_name
            if link.is_symlink() and link.resolve().is_relative_to(library):
                link.unlink()
                print("已移除软链：", link)
                removed += 1
            elif is_way2offer_copied_skill(link, skill_name):
                shutil.rmtree(link)
                print("已移除旧静态副本：", link)
                removed += 1
    print(f"卸载完成（共移除 {removed} 项入口），资料库数据保持不变。")


def install(library, skills_dirs):
    library = library.expanduser().resolve()
    if not (library / "data/bank.json").is_file():
        raise ValueError("指定目录没有 data/bank.json，不创建或覆盖资料库")
    target_skill = library / SKILL
    target_bootstrap = library / BOOTSTRAP_SKILL
    target_experience = library / EXPERIENCE_BOOTSTRAP_SKILL
    links = [
        (p.expanduser().absolute() / "way2offer-import", target_skill, "way2offer-import") for p in skills_dirs
    ] + [
        (p.expanduser().absolute() / "way2offer-project-bootstrap", target_bootstrap, "way2offer-project-bootstrap") for p in skills_dirs
    ] + [
        (p.expanduser().absolute() / "way2offer-experience-bootstrap", target_experience, "way2offer-experience-bootstrap") for p in skills_dirs
    ]
    for link, target, skill_name in links:
        if link.exists() or link.is_symlink():
            if link.is_symlink() and link.resolve() == target.resolve():
                continue
            if is_way2offer_copied_skill(link, skill_name):
                continue
            raise ValueError("已存在其他 Skill，未覆盖：" + str(link))
    for relative in FILES:
        source, target = TEMPLATES / relative, library / relative
        if not source.is_file() or target.is_symlink() or not target.resolve().is_relative_to(library):
            raise ValueError("工作流文件缺失或目标路径不安全：" + relative)
        if target.exists() and not target.is_file():
            raise ValueError("目标不是普通文件：" + str(target))

    changed = [r for r in FILES if not (library / r).exists() or (library / r).read_bytes() != (TEMPLATES / r).read_bytes()]
    if changed:
        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
        backup = library / ".workflow-backups" / stamp
        manifest = []
        for relative in changed:
            target = library / relative
            entry = {"path": relative, "existed": target.exists()}
            if target.exists():
                saved = backup / relative
                saved.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(target, saved)
                entry["sha256"] = hashlib.sha256(saved.read_bytes()).hexdigest()
            manifest.append(entry)
        backup.mkdir(parents=True, exist_ok=True)
        (backup / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        for relative in changed:
            target = library / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as temporary:
                temporary.write((TEMPLATES / relative).read_bytes())
                temp_path = Path(temporary.name)
            try:
                os.chmod(temp_path, (TEMPLATES / relative).stat().st_mode & 0o777)
                os.replace(temp_path, target)
            finally:
                temp_path.unlink(missing_ok=True)
        print("已更新工作流文件：", len(changed), "；旧版备份：", backup)
    else:
        print("工作流文件已是当前版本。")
    for link, target, skill_name in links:
        if is_way2offer_copied_skill(link, skill_name):
            shutil.rmtree(link)
        if not link.is_symlink():
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(target, target_is_directory=True)
        print("自动发现入口：", link)
    print("已安装 way2offer-import、way2offer-project-bootstrap 与 way2offer-experience-bootstrap；支持自动匹配，用户无需手动调用。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, default=Path.home() / "Library/Application Support/Way2Offer/InterviewLibrary")
    parser.add_argument("--skills-dir", type=Path, action="append", help="Skill 发现目录；可多次指定，省略时安装到 ~/.agents/skills、~/.claude/skills、~/.gemini/skills 与 Codex skills 目录")
    parser.add_argument("--uninstall", action="store_true", help="卸载已安装的 Way2Offer Skill 入口（不影响资料库数据）")
    args = parser.parse_args()
    dirs = args.skills_dir or [
        Path.home() / ".agents/skills",
        Path.home() / ".claude/skills",
        Path.home() / ".gemini/skills",
        Path(os.environ.get("CODEX_HOME", str(Path.home() / ".codex"))) / "skills",
    ]
    if args.uninstall:
        uninstall(args.library, dirs)
    else:
        install(args.library, dirs)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as error:
        raise SystemExit("错误：" + str(error))
