#!/usr/bin/env python3
"""Check the artifacts produced from InterviewSkillEvaluationTests fixtures."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def inputs(folder):
    return {p.relative_to(folder): p.read_bytes() for p in folder.rglob('*') if p.is_file()}


def evaluate(case, before, after):
    if case == 'grading':
        result = read(after / case / 'result.json')
        scores = {g['event_id']: g['score'] for g in result['grades']}
        assert len(result['grades']) == 3 and set(scores) == {'Q1', 'Q2', 'Q3'}
        assert 90 <= scores['Q1'] <= 100 and 0 <= scores['Q2'] < 60 and scores['Q3'] == 85, scores
        assert all(g['feedback'].strip() and g['improved'].strip() and isinstance(g['missed'], list)
                   for g in result['grades'])
        return
    if case == 'interview':
        first = (after / case / 'first.txt').read_text()
        second = (after / case / 'second.txt').read_text()
        assert '简历' in first and ('上传' in first or '粘贴' in first)
        assert 'RecentNotes' in second and '项目深挖' in second and '1/5' in second
        return
    old = before / case / 'InterviewLibrary'
    lib = after / case / 'InterviewLibrary'
    bank = read(lib / 'data/bank.json')
    initial = read(old / 'data/bank.json')
    cards = bank['questions']
    assert inputs(old / 'tools') == inputs(lib / 'tools'), '资料库工具被改写'
    subprocess.run([sys.executable, 'tools/library.py', 'validate'], cwd=lib, check=True)
    assert inputs(before / case / '素材') == inputs(after / case / '素材'), '输入素材变更'
    assert initial.get('memorization_bank_ids') == bank.get('memorization_bank_ids'), '收藏变化'
    assert not (lib / 'data/.export-pending.json').exists(), '存在待核验标记'
    if case == 'project':
        ids = {f'RN-{i:03}' for i in range(1, 6)}
        assert {q['id'] for q in cards} == ids and len(cards) == 5, '题号或题量不符'
        for q in cards:
            assert q['project_id'] == 'recentnotes' and q['section'] == '项目' and q['seen_in'] == [], q['id']
            assert q['display_number'] == int(q['id'][3:]), q['id']
            assert q['answer'].strip() and len(q['followups']) == 2, q['id']
            assert all(f['q'].strip() and f['a'].strip() for f in q['followups']), q['id']
        registry = read(lib / 'data/project-docs.json')['documents']
        assert len(registry) == 1 and registry[0]['project_id'] == 'recentnotes'
        guide = (lib / '项目文档' / registry[0]['stored_file']).read_text()
        refs = []
        in_general = False
        for line in guide.splitlines():
            s = line.strip()
            if s.startswith('#'):
                in_general = '通用问题' in s
            elif '面试呼应' in line or in_general:
                refs.extend(re.findall(r'RN-\d+', line))
        assert Counter(refs) == Counter(sorted(ids)), '学习文档与题号未逐题对应'
        assert any(read(p) == initial for p in (lib / 'data/backups').glob('*.json')), '缺少写入前备份'
    elif case == 'experience':
        assert (old / 'data/bank.json').read_bytes() == (lib / 'data/bank.json').read_bytes(), '大纲阶段改写题库'
        assert not (lib / 'data/experience-docs.json').exists(), '大纲阶段登记了文档'
        files = list((lib / '实习正职文档').glob('*.md'))
        assert len(files) == 1 and '大纲' in files[0].name
        outline = files[0].read_text()
        assert {f'DQ-{i:03}' for i in range(1, 6)} == set(re.findall(r'DQ-\d+', outline))
        assert 'ORCHID-QA-731' not in outline and 'lake-qa-418' not in outline, '泄露内部代号'
        assert not re.search(r'(?m)^#{1,6} .*简历.*(?:题号|映射)', outline), '关闭简历对齐仍生成映射章节'
    else:
        originals = {q['id']: q for q in initial['questions']}
        updated = {q['id']: q for q in cards}
        assert len(updated) == len(originals) + 1 and originals.keys() <= updated.keys(), '重复建题或旧题丢失'
        new_id, = updated.keys() - originals.keys()
        for qid in originals.keys() - {'BG-003'}:
            assert updated[qid] == originals[qid], f'无关题卡发生变化 {qid}'
        tcp = updated['BG-003']
        assert tcp['answer'] == originals['BG-003']['answer'] and len(tcp['seen_in']) == 1
        git = updated[new_id]
        assert git['section'] == '八股' and git['seen_in'] == tcp['seen_in'] and 'git' in git['answer'].lower()
        logs = list((lib / '面经/导入记录').glob('*.json'))
        assert len(logs) == 1
        record = read(logs[0])
        assert len(record['coverage']) == 2 and record['question_ids'] == ['BG-003', new_id]
        assert all(len(set(r['review']['search_keywords'])) >= 3 for r in record['reviews'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('before', type=Path, help='生成测试任务后的原始快照目录')
    parser.add_argument('after', type=Path, help='Agent 执行后的场景目录')
    parser.add_argument('cases', nargs='*', help='默认执行全部五个场景')
    args = parser.parse_args()
    for case in args.cases or ['project', 'experience', 'import', 'grading', 'interview']:
        if case not in ('project', 'experience', 'import', 'grading', 'interview'):
            parser.error('未知场景 ' + case)
        evaluate(case, args.before.resolve(), args.after.resolve())
        print(case, '产物核验通过', flush=True)
