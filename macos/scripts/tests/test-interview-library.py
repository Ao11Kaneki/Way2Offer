#!/usr/bin/env python3
"""Exercise the shipped Agent tool in a disposable runtime library."""
import json
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

TEMPLATES = Path(__file__).resolve().parents[2] / 'Sources/Way2Offer/Resources/InterviewAgent'

class LibraryToolTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        shutil.copytree(TEMPLATES, self.root, dirs_exist_ok=True)
        (self.root / 'data').mkdir()
        self.source = self.root / 'src/Service.java'
        self.source.parent.mkdir()
        self.source.write_text('class Service { void cache() {} }')
        self.write('data/bank.json', {'projects': [{'id':'p', 'name':'项目', 'prefix':'PJ', 'source_root':str(self.source.parent)}], 'questions': [], 'unknown':{'keep':True}})
        self.write('data/coach-config.json', {'priority_tag':'重点高频'})
    def tearDown(self):
        self.temp.cleanup()
    def write(self, name, value):
        (self.root / name).write_text(json.dumps(value, ensure_ascii=False))
    def read(self, name):
        return json.loads((self.root / name).read_text())
    def run_tool(self, *args, success=True, preview=True):
        if args[0] == 'import' and '--dry-run' not in args and '--preview-token' not in args and preview:
            result = self.run_tool(*args, '--dry-run', success=success)
            if not success:
                return result
            token = result.stdout.split('preview_token: ')[1].strip()
            args = (*args, '--preview-token', token)
        result = subprocess.run([sys.executable, str(self.root / 'tools/library.py'), *args], capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result
    def packet(self, **question):
        q = {'title':'缓存穿透', 'section':'八股', 'topic':'Redis', 'answer':'先区分问题，再选择空值缓存或布隆过滤器。', 'memorization_answer':'1. **穿透**：不存在的数据可缓存空值。\n2. **边界**：布隆过滤器可能误判。', 'key_points':['空值缓存'], 'boundaries':['误判边界']}
        q.update(question)
        self.write_packet([q])
    def write_packet(self, questions):
        bank = self.read('data/bank.json')
        for q in questions:
            matches = [old for old in bank['questions'] if old['id'] == q.get('id') or old['title'] == q.get('title')]
            q.setdefault('review', {'search_keywords':['缓存穿透','布隆过滤器','不存在的数据'], 'candidate_ids':[old['id'] for old in matches], 'decision':'match' if matches else 'new', 'reason':'已比较候选题的考点与场景', 'topic_reason':'按主要技术机制选择主题', 'status':'verified', 'evidence':[]})
            if q.get('section') == '项目':
                q['review']['evidence'] = [{'path':str(self.source), 'symbol':'Service.cache', 'sha256':hashlib.sha256(self.source.read_bytes()).hexdigest(), 'note':'验证缓存入口的实际实现'}]
        self.write('packet.json', {'workflow_version':2, 'source':{'name':'2026-11-02 公司 一面', 'company':'公司', 'raw_text':'面经原文'}, 'coverage':[{'text':'面经原文', 'question_indexes':list(range(len(questions))), 'reason':'按实际考点拆题'}], 'questions':questions})
    def test_dry_run_then_idempotent_import_preserves_unknown_data(self):
        self.packet()
        before = (self.root / 'data/bank.json').read_bytes()
        self.run_tool('import', str(self.root / 'packet.json'), '--dry-run')
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.assertFalse((self.root / 'data/backups').exists())
        self.run_tool('import', str(self.root / 'packet.json'))
        self.run_tool('import', str(self.root / 'packet.json'))
        bank = self.read('data/bank.json')
        self.assertEqual(len(bank['questions']), 1)
        self.assertEqual(len(bank['questions'][0]['seen_in']), 1)
        self.assertEqual(bank['unknown'], {'keep':True})
        self.assertNotIn('review', bank['questions'][0])
        self.assertEqual(len(list((self.root / 'data/backups').glob('*.json.gz'))), 2)
        self.assertEqual(len(list((self.root / '面经/导入记录').glob('*.json'))), 1)
        rec = next((self.root / '面经/导入记录').glob('*.json'))
        rec_data = json.loads(rec.read_text(encoding='utf-8'))
        self.assertNotIn('raw_text', rec_data['source'])
        self.assertTrue(rec_data['source']['raw_file'].startswith('面经/原文/'))
        self.assertTrue(rec_data['source']['raw_sha256'])
        self.run_tool('validate'); self.run_tool('finalize')
        self.assertFalse((self.root / 'data/.export-pending.json').exists())
    def test_project_ranking_validation_and_same_rank_across_projects(self):
        bank = self.read('data/bank.json')
        bank['projects'].append({'id': 'other', 'name': '另一个项目'})
        def question(qid, project='p', rank=1, section='项目'):
            return {'id': qid, 'title': qid, 'section': section, 'project_id': project, 'answer': '当前答案', 'interview_rank': rank}
        bank['questions'] = [question('A'), question('B', project='other')]
        self.write('data/bank.json', bank); self.run_tool('validate')
        for value in [None, True, '1', 0, -1, 1.5, 2147483648]:
            bank['questions'] = [question('A', rank=value)]
            self.write('data/bank.json', bank); self.run_tool('validate', success=False)
        bank['questions'] = [question('A'), question('B')]
        self.write('data/bank.json', bank); self.run_tool('validate', success=False)
        bank['questions'] = [question('A', section='八股')]
        self.write('data/bank.json', bank); self.run_tool('validate', success=False)
    def test_import_keeps_existing_rank_and_ranking_finalize_checks_expected_values(self):
        self.packet(); self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        bank = self.read('data/bank.json'); q = bank['questions'][0]
        q.update(section='项目', project_id='p', interview_rank=2, followups=[{'q':'一', 'a':'答一'}, {'q':'二', 'a':'答二'}])
        self.write('data/bank.json', bank)
        self.write_packet([{'id': q['id']}]); self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p'); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['interview_rank'], 2)
        self.write('data/.export-pending.json', {'question_ids': [], 'ranking_question_ids': [q['id']], 'ranking_expected': {q['id']: 1}})
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root/'data/.export-pending.json').exists())
        self.write('data/.export-pending.json', {'question_ids': [], 'ranking_question_ids': [q['id']], 'ranking_expected': {q['id']: 2}})
        self.run_tool('finalize'); self.assertFalse((self.root/'data/.export-pending.json').exists())
    def test_display_numbers_and_optional_frequency_validate(self):
        bank = self.read('data/bank.json')
        q = {'id': 'PJ-034', 'title': '项目介绍', 'section': '项目', 'project_id': 'p', 'answer': '答案',
             'display_number': 1, 'archived_seen_in': ['旧面经'], 'frequency_reset_at': '2026-11-16'}
        bank['questions'] = [q]
        self.write('data/bank.json', bank); self.run_tool('validate')
        for value in [None, True, '1', 0, -1, 1.5, 2147483648]:
            q['display_number'] = value
            self.write('data/bank.json', bank); self.run_tool('validate', success=False)
        q['display_number'] = 1
        bank['questions'].append({**q, 'id': 'PJ-045'})
        self.write('data/bank.json', bank); self.run_tool('validate', success=False)
        bank['questions'].pop(); q['archived_seen_in'] = 3
        self.write('data/bank.json', bank); self.run_tool('validate', success=False)
    def test_reset_sources_accumulate_once_and_keep_number_and_archive(self):
        self.packet(); self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        bank = self.read('data/bank.json'); q = bank['questions'][0]
        q.update(section='项目', project_id='p', id='PJ-034', display_number=1,
                 archived_seen_in=q.pop('seen_in'), frequency_reset_at='2026-11-16')
        self.write('data/bank.json', bank)
        expected = {'archived_seen_in': q['archived_seen_in'], 'frequency_reset_at': q['frequency_reset_at']}
        pending = {'question_ids': [], 'numbering_expected': {q['id']: 1}, 'frequency_reset_expected': {q['id']: expected}}
        self.write('data/.export-pending.json', pending); self.run_tool('finalize')
        self.write_packet([{'id': q['id']}])
        # Disabled by default: project seen_in must not accumulate.
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p'); self.run_tool('finalize')
        self.assertEqual(len(self.read('data/bank.json')['questions'][0]['seen_in']), 0)
        # Enabled via coach-config.json: accumulates once per unique source.
        cfg = self.read('data/coach-config.json'); cfg['count_project_seen_in'] = True
        self.write('data/coach-config.json', cfg)
        for _ in range(2):
            self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p'); self.run_tool('finalize')
        saved = self.read('data/bank.json')['questions'][0]
        self.assertEqual(len(saved['seen_in']), 1)
        self.assertEqual(saved['display_number'], 1)
        self.assertEqual(saved['archived_seen_in'], q['archived_seen_in'])
        self.write('data/.export-pending.json', pending); self.run_tool('finalize', success=False)
        pending.pop('frequency_reset_expected'); pending['numbering_expected'][q['id']] = 2
        self.write('data/.export-pending.json', pending); self.run_tool('finalize', success=False)
    def test_invalid_new_question_cannot_mutate_bank(self):
        self.packet(section='项目', project_id='p', followups=[])
        before = (self.root / 'data/bank.json').read_bytes()
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p', success=False)
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.assertFalse((self.root / 'data/backups').exists())
        self.packet(section='项目', project_id='p', followups=[{'q':'空值缓存如何设置？','a':'按数据更新要求设置过期。'}, {'q':'布隆过滤器边界？','a':'可能误判。'}])
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p'); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['id'], 'PJ-001')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['display_number'], 1)
    def test_project_requires_explicit_matching_scope(self):
        followups = [{"q": "入口？", "a": "Service.cache。"}, {"q": "边界？", "a": "以源码为准。"}]
        self.packet(section="项目", project_id="p", followups=followups)
        path = str(self.root / "packet.json")
        self.assertIn("明确指定", self.run_tool("import", path, success=False).stderr)
        preview = self.run_tool("import", path, "--project-interview", "p", "--dry-run")
        token = preview.stdout.split("preview_token: ")[1].strip()
        self.run_tool("import", path, "--preview-token", token, success=False)
        self.run_tool("import", path, "--project-interview", "p", "--preview-token", token)
        self.run_tool("finalize")
        bank = self.read("data/bank.json")
        self.write_packet([{"id": bank["questions"][0]["id"]}])
        self.run_tool("import", path, success=False)
        self.assertEqual(self.read("data/bank.json"), bank)

    def test_algorithm_import_never_accumulates_frequency_or_method_summary(self):
        self.write_packet([{"title": "括号生成", "section": "算法", "topic": "回溯",
                            "algorithm_set": "LeetCode Hot 100"}])
        path = str(self.root / "packet.json")
        self.run_tool("import", path)
        self.run_tool("finalize")
        card = self.read("data/bank.json")["questions"][0]
        self.assertEqual(card["topic"], "回溯")
        self.assertEqual(card["algorithm_set"], "LeetCode Hot 100")
        self.assertNotIn("method_summary", card)
        self.assertNotIn("answer", card)
        self.assertNotIn("memorization_answer", card)
        self.assertNotIn("seen_in", card)
        self.assertNotIn("archived_seen_in", card)
        self.assertNotIn("frequency_reset_at", card)
        # Re-matching the same algorithm card must still never write seen_in.
        self.write_packet([{"id": card["id"]}])
        self.run_tool("import", path)
        self.run_tool("finalize")
        updated = self.read("data/bank.json")["questions"][0]
        self.assertNotIn("seen_in", updated)

    def test_removed_business_section_cannot_be_reintroduced_by_import(self):
        self.packet(section='业务', topic='协作与复盘')
        before = (self.root / 'data/bank.json').read_bytes()
        self.run_tool('import', str(self.root / 'packet.json'), success=False)
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.packet(section='八股', topic='业务场景')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        saved = self.read('data/bank.json')['questions'][0]
        self.assertEqual(saved['section'], '八股')
        self.assertEqual(saved['topic'], '业务场景')
    def test_user_managed_catalog_is_authoritative_and_survives_import_and_finalize(self):
        bank = self.read('data/bank.json')
        bank['topic_catalog'] = {'存储引擎':['LSM Tree'], '空大类':[]}
        bank['memorization_bank_ids'] = []
        self.write('data/bank.json', bank)
        self.packet(topic='LSM Tree/写放大')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        saved = self.read('data/bank.json')
        self.assertEqual(saved['topic_catalog'], bank['topic_catalog'])
        self.assertEqual(saved['memorization_bank_ids'], [])
        self.assertEqual(saved['questions'][0]['topic'], 'LSM Tree/写放大')
        saved['memorization_bank_ids'] = ['BG-001']
        self.write('data/bank.json', saved)
        self.packet(id='BG-001', title='同题的新问法', topic='LSM Tree/压缩')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['memorization_bank_ids'], ['BG-001'])
        self.packet(title='旧默认目录不再生效', topic='Redis')
        self.run_tool('import', str(self.root / 'packet.json'), success=False)
    def test_invalid_catalog_and_selection_are_rejected_without_mutation(self):
        for catalog in ({'重复':['Redis', 'redis']}, {'大类/章节':[]}, {'AI':['Java'], 'Java':[]}, {'错误':'主题'}, {'其他':[]}):
            bank = self.read('data/bank.json'); bank['topic_catalog'] = catalog
            self.write('data/bank.json', bank)
            self.run_tool('validate', success=False)
        bank.pop('topic_catalog')
        bank['memorization_bank_ids'] = ['不存在的题号']
        self.write('data/bank.json', bank)
        self.run_tool('validate', success=False)
    def test_project_chapter_cannot_be_imported_as_bagu_topic(self):
        self.packet(title='ThreadLocal 的原理与内存泄漏风险是什么？', topic='诊断助手与工具边界')
        before = (self.root / 'data/bank.json').read_bytes()
        result = self.run_tool('import', str(self.root / 'packet.json'), '--dry-run', success=False)
        self.assertIn('topics.json', result.stderr)
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.packet(title='ThreadLocal 的原理与内存泄漏风险是什么？', topic='Java并发/ThreadLocal')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['topic'], 'Java并发/ThreadLocal')
    def test_topic_only_update_is_validated_without_changing_answers(self):
        self.packet(); self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        original = self.read('data/bank.json')['questions'][0]
        self.packet(id=original['id'], topic='目录多级缓存')
        before = (self.root / 'data/bank.json').read_bytes()
        self.run_tool('import', str(self.root / 'packet.json'), success=False)
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.packet(id=original['id'], topic='Redis/一致性')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        updated = self.read('data/bank.json')['questions'][0]
        self.assertEqual(updated['answer'], original['answer'])
        self.assertEqual(updated['seen_in'], original['seen_in'])
        self.assertEqual(updated['topic'], 'Redis/一致性')
    def test_topic_only_finalize_checks_ids_and_preserves_legacy_answers(self):
        self.write('data/bank.json', {'projects':[], 'questions':[{'id':'BG-002','title':'ThreadLocal','section':'八股','topic':'Java并发/ThreadLocal','answer':'历史答案'}]})
        self.write('data/.export-pending.json', {'question_ids':[], 'topic_question_ids':['BG-missing']})
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())
        self.write('data/.export-pending.json', {'question_ids':[], 'topic_question_ids':['BG-002']})
        self.run_tool('validate'); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['answer'], '历史答案')
        self.assertFalse((self.root / 'data/.export-pending.json').exists())
    def test_pending_changes_survive_multiple_imports(self):
        self.packet(); self.run_tool('import', str(self.root / 'packet.json'))
        self.packet(title='线程池'); self.run_tool('import', str(self.root / 'packet.json'))
        self.assertEqual(self.read('data/.export-pending.json')['question_ids'], ['BG-001','BG-002'])
        bank = self.read('data/bank.json'); bank['questions'][0]['answer'] = ''
        self.write('data/bank.json', bank)
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())
    def test_metadata_only_legacy_question_import_does_not_require_rewriting_answer(self):
        self.write('data/bank.json', {'projects':[], 'questions':[{'id':'BG-001','title':'旧题','section':'八股','answer':'历史答案'}]})
        self.write_packet([{'id':'BG-001'}])
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['answer'], '历史答案')
    def test_single_answer_revision_clears_stale_legacy_summary_and_boundaries(self):
        self.packet(memorization_answer='**空值缓存**挡穿透，TTL 控制陈旧时间。')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        q = self.read('data/bank.json')['questions'][0]
        self.assertIn('**空值缓存**', q['memorization_answer'])
        detailed = q['answer']
        self.packet(id=q['id'], memorization_answer='**穿透**：查不存在的数据，缓存空值。')
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        self.assertEqual(self.read('data/bank.json')['questions'][0]['answer'], detailed)
        self.packet(id=q['id'], answer='改用单一背诵答案：\n\n- **新方案**：直接展示。')
        packet = self.read('packet.json'); packet['questions'][0].pop('memorization_answer', None); packet['questions'][0].pop('boundaries', None)
        self.write('packet.json', packet)
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        updated = self.read('data/bank.json')['questions'][0]
        self.assertIn('新方案', updated['answer'])
        self.assertNotIn('memorization_answer', updated)
        self.assertNotIn('boundaries', updated)
    def test_invalid_summary_does_not_write_and_summary_only_review_supports_legacy(self):
        self.packet(memorization_answer=['格式错误'])
        before = (self.root / 'data/bank.json').read_bytes()
        self.run_tool('import', str(self.root / 'packet.json'), success=False)
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.write('data/bank.json', {'projects':[], 'questions':[{'id':'BG-001','title':'旧题','section':'八股','answer':'历史答案'}]})
        self.write('data/.export-pending.json', {'question_ids':[], 'memorization_question_ids':['BG-001']})
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())
        bank = self.read('data/bank.json'); bank['questions'][0]['memorization_answer'] = '**旧题**的背诵要点。'
        self.write('data/bank.json', bank)
        self.run_tool('validate'); self.run_tool('finalize')

    def test_new_question_allows_single_answer_and_rejects_missing_review(self):
        self.packet()
        packet = self.read('packet.json'); packet['questions'][0].pop('memorization_answer', None); packet['questions'][0].pop('boundaries', None)
        self.write('packet.json', packet)
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        self.assertNotIn('memorization_answer', self.read('data/bank.json')['questions'][0])
        self.packet()
        packet = self.read('packet.json'); packet['questions'][0].pop('review')
        self.write('packet.json', packet)
        before = (self.root / 'data/bank.json').read_bytes()
        self.run_tool('import', str(self.root / 'packet.json'), success=False)
        self.assertEqual((self.root / 'data/bank.json').read_bytes(), before)
        self.assertFalse((self.root / 'data/.export-pending.json').exists())

    def test_personal_interview_import_preserves_all_items_and_links_only(self):
        # Seed one existing bank question first via normal (non-personal) import
        self.packet()
        self.run_tool('import', str(self.root / 'packet.json'))
        self.run_tool('finalize')
        bank_before = self.read('data/bank.json')
        existing_id = bank_before['questions'][0]['id']
        # Attempting to create a new bank question in --personal mode must fail
        new_q_packet = self.read('packet.json')
        new_q_packet['source'].update({'name': '2026-12-01 字节跳动 一面', 'is_personal': True})
        self.write('bad-personal.json', new_q_packet)
        self.run_tool('import', str(self.root / 'bad-personal.json'), '--personal', success=False)
        # Valid personal packet preserves both linked & unlinked items without creating new bank questions
        personal_packet = {
            'workflow_version': 2,
            'source': {
                'name': '2026-12-01 字节跳动 一面', 'company': '字节跳动', 'role': '后端开发',
                'round': '一面', 'interview_date': '2026-12-01', 'category': '日常实习', 'result': '通过',
                'notes': '整体顺畅', 'is_personal': True, 'project_review_status': 'confirmed',
                'raw_text': '1. 讲一下缓存穿透\n2. 聊一下你印象最深的线上故障'
            },
            'items': [
                {'id': 'item-1', 'raw_question': '讲一下缓存穿透', 'followups': [{'q': '布隆过滤器误判怎么办？', 'a': '配合空值缓存兜底'}, {'q': '空值缓存 TTL 怎么设？', 'a': '一般设 30-60 秒短 TTL'}], 'covered_points': ['准确答出空值缓存与布隆过滤器'], 'missed': ['遗漏布隆过滤器误判放行边界'], 'linked_question_ids': [existing_id], 'note': '缓存穿透主回答'},
                {'id': 'item-2', 'raw_question': '聊一下你印象最深的线上故障', 'linked_question_ids': []}
            ]
        }
        self.write('personal.json', personal_packet)
        self.run_tool('import', str(self.root / 'personal.json'), '--personal')
        self.run_tool('finalize')
        bank = self.read('data/bank.json')
        self.assertEqual(len(bank['questions']), len(bank_before['questions']))
        q = bank['questions'][0]
        self.assertIn(personal_packet['source']['name'], q['seen_in'])
        self.assertEqual(q['personal_seen_in'], [personal_packet['source']['name']])
        self.assertEqual(len(bank['personal_interviews']), 1)
        iv = bank['personal_interviews'][0]
        self.assertEqual(iv['company'], '字节跳动')
        self.assertEqual(iv['category'], '日常实习')
        self.assertEqual(iv['role'], '后端开发')
        self.assertEqual(len(iv['items']), 2)
        self.assertEqual(iv['items'][0]['question_id'], existing_id)
        self.assertEqual(iv['items'][0]['followups'], [{'q': '布隆过滤器误判怎么办？', 'a': '配合空值缓存兜底'}, {'q': '空值缓存 TTL 怎么设？', 'a': '一般设 30-60 秒短 TTL'}])
        self.assertEqual(iv['items'][0]['covered_points'], ['准确答出空值缓存与布隆过滤器'])
        self.assertEqual(iv['items'][0]['missed'], ['遗漏布隆过滤器误判放行边界'])
        self.assertNotIn('followups', iv['items'][1])
        self.assertNotIn('covered_points', iv['items'][1])
        self.assertEqual(iv['items'][1]['question_id'], '')
        self.assertEqual(iv['items'][1]['raw_question'], '聊一下你印象最深的线上故障')

    def test_formal_import_requires_preview_of_exact_packet_and_bank(self):
        self.packet()
        path = str(self.root / 'packet.json')
        self.run_tool('import', path, success=False, preview=False)
        preview = self.run_tool('import', path, '--dry-run')
        token = preview.stdout.split('preview_token: ')[1].strip()
        packet = self.read('packet.json'); packet['questions'][0]['title'] = '修改过的题干'
        self.write('packet.json', packet)
        self.run_tool('import', path, '--preview-token', token, success=False)
        preview = self.run_tool('import', path, '--dry-run')
        token = preview.stdout.split('preview_token: ')[1].strip()
        bank = self.read('data/bank.json'); bank['concurrent_edit'] = True
        self.write('data/bank.json', bank)
        self.run_tool('import', path, '--preview-token', token, success=False)
        self.assertFalse((self.root / 'data/backups').exists())
        self.run_tool('import', path)
        self.assertTrue(self.read('data/bank.json')['concurrent_edit'])

    def test_coverage_must_refer_to_raw_text_and_every_imported_question(self):
        for coverage in [[], [{'text':'虚构的摘要', 'question_indexes':[0]}], [{'text':'面经原文', 'question_indexes':[1]}], [{'text':'面经原文', 'question_indexes':[], 'reason':'无法判断'}]]:
            self.packet()
            packet = self.read('packet.json'); packet['coverage'] = coverage
            self.write('packet.json', packet)
            self.run_tool('import', str(self.root / 'packet.json'), success=False)
        self.assertEqual(self.read('data/bank.json')['questions'], [])

    def test_unresolved_original_question_blocks_finalize_until_reimported(self):
        self.packet()
        packet = self.read('packet.json')
        packet['coverage'].append({'text':'面经原文', 'question_indexes':[], 'reason':'这一问的重复关系仍待确认'})
        self.write('packet.json', packet)
        self.run_tool('import', str(self.root / 'packet.json'))
        result = self.run_tool('finalize', success=False)
        self.assertIn('待处理', result.stderr)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())
        self.packet()
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        self.assertEqual(len(self.read('data/bank.json')['questions']), 1)

    def test_intentionally_skipped_coverage_passes_finalize_and_validates_shape(self):
        # skipped=True with non-empty question_indexes or missing reason must be rejected at import
        self.packet()
        bad_nonempty = self.read('packet.json')
        bad_nonempty['coverage'][0]['skipped'] = True
        self.write('packet.json', bad_nonempty)
        self.run_tool('import', str(self.root / 'packet.json'), success=False)

        self.packet()
        bad_noreason = self.read('packet.json')
        bad_noreason['coverage'].append({'text':'面经原文', 'question_indexes':[], 'skipped':True})
        self.write('packet.json', bad_noreason)
        self.run_tool('import', str(self.root / 'packet.json'), success=False)

        # skipped=True with empty question_indexes + reason passes import AND finalize cleanly
        self.packet()
        ok_packet = self.read('packet.json')
        ok_packet['coverage'].append({'text':'面经原文', 'question_indexes':[], 'skipped':True, 'reason':'自我介绍为非技术开放题，确认跳过不入库'})
        self.write('packet.json', ok_packet)
        self.run_tool('import', str(self.root / 'packet.json'))
        self.run_tool('finalize')
        self.assertFalse((self.root / 'data/.export-pending.json').exists())
        self.assertEqual(len(self.read('data/bank.json')['questions']), 1)

    def test_project_evidence_must_exist_match_content_and_remain_current(self):
        followups = [{'q':'缓存入口？','a':'Service.cache。'}, {'q':'缓存边界？','a':'没有实现其他处理。'}]
        self.packet(section='项目', project_id='p', followups=followups)
        packet = self.read('packet.json'); packet['questions'][0]['review']['evidence'] = []
        self.write('packet.json', packet)
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p', success=False)
        self.packet(section='项目', project_id='p', followups=followups)
        packet = self.read('packet.json'); packet['questions'][0]['review']['evidence'][0]['sha256'] = '0' * 64
        self.write('packet.json', packet)
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p', success=False)
        self.packet(section='项目', project_id='p', followups=followups)
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p')
        self.source.write_text('class Service { void changed() {} }')
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())

    def test_unverified_project_can_be_saved_but_cannot_be_finalized(self):
        self.packet(section='项目', project_id='p', followups=[{'q':'入口？','a':'待核验。'}, {'q':'边界？','a':'待核验。'}], answer_status='待核验')
        packet = self.read('packet.json')
        packet['questions'][0]['review'].update(status='pending', evidence=[])
        self.write('packet.json', packet)
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p')
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())
        question_id = self.read('data/bank.json')['questions'][0]['id']
        self.write_packet([{'id':question_id}])
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p', success=False)
        self.packet(id=question_id, section='项目', project_id='p', followups=[{'q':'缓存入口？','a':'Service.cache。'}, {'q':'实现边界？','a':'以源码为准。'}], answer_status='verified')
        self.run_tool('import', str(self.root / 'packet.json'), '--project-interview', 'p'); self.run_tool('finalize')
        self.assertFalse((self.root / 'data/.export-pending.json').exists())

    def test_review_must_agree_with_match_and_record_distinct_searches(self):
        self.packet(); self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        for update in [{'search_keywords':['Redis','Redis','redis']}, {'candidate_ids':['BG-missing']}, {'decision':'new'}]:
            self.packet(id='BG-001')
            packet = self.read('packet.json'); packet['questions'][0]['review'].update(update)
            self.write('packet.json', packet)
            self.run_tool('import', str(self.root / 'packet.json'), success=False)
        self.assertFalse((self.root / 'data/.export-pending.json').exists())

    def test_changed_or_deleted_imported_question_and_changed_record_cannot_finalize(self):
        self.packet(); self.run_tool('import', str(self.root / 'packet.json'))
        original = self.read('data/bank.json')
        bank = self.read('data/bank.json'); bank['questions'][0]['answer'] = '未审查的不同答案'
        self.write('data/bank.json', bank)
        self.run_tool('finalize', success=False)
        bank['questions'] = []; self.write('data/bank.json', bank)
        self.run_tool('finalize', success=False)
        self.write('data/bank.json', original)
        record = next((self.root / '面经/导入记录').glob('*.json'))
        record.write_text('{}')
        self.run_tool('finalize', success=False)
        self.assertTrue((self.root / 'data/.export-pending.json').exists())

    def test_summary_only_import_preserves_incomplete_legacy_reference(self):
        self.write('data/bank.json', {'projects':[], 'questions':[{'id':'BG-001','title':'旧题','section':'八股','answer':'历史答案'}]})
        self.write_packet([{'id':'BG-001','memorization_answer':'1. **旧题**：只补背诵内容。'}])
        self.run_tool('import', str(self.root / 'packet.json')); self.run_tool('finalize')
        q = self.read('data/bank.json')['questions'][0]
        self.assertEqual(q['answer'], '历史答案')
        self.assertNotIn('key_points', q)

    def test_shipped_demo_bank_passes_validate(self):
        demo = json.loads((TEMPLATES / 'templates/demo-bank.json').read_text(encoding='utf-8'))
        self.write('data/bank.json', demo)
        self.run_tool('validate')

    def test_project_docs_registry_validation(self):
        doc_path = self.root / '项目文档/系统全景.md'
        doc_path.parent.mkdir(parents=True, exist_ok=True)
        doc_path.write_text('# 全景\n', encoding='utf-8')
        valid = {
            'schema_version': 1,
            'link_questions': True,
            'documents': [{
                'id': 'doc-1', 'project_id': 'p', 'title': '系统全景',
                'mode': 'copied', 'stored_file': '系统全景.md', 'added_at': '2026-12-04T23:30:00+08:00'
            }]
        }
        self.write('data/project-docs.json', valid)
        self.run_tool('validate')

        # Missing required added_at must fail.
        bad = json.loads(json.dumps(valid))
        bad['documents'][0].pop('added_at')
        self.write('data/project-docs.json', bad)
        self.run_tool('validate', success=False)

        # Redundant 项目文档/ prefix in stored_file must fail.
        bad = json.loads(json.dumps(valid))
        bad['documents'][0]['stored_file'] = '项目文档/系统全景.md'
        self.write('data/project-docs.json', bad)
        self.run_tool('validate', success=False)

        # Unregistered project_id must fail.
        bad = json.loads(json.dumps(valid))
        bad['documents'][0]['project_id'] = 'unknown-project'
        self.write('data/project-docs.json', bad)
        self.run_tool('validate', success=False)

    def test_multi_project_and_experience_single_interview_import(self):
        src2 = self.root / 'src2/Engine.java'
        src2.parent.mkdir()
        src2.write_text('class Engine { void run() {} }')
        bank = self.read('data/bank.json')
        bank['projects'].append({'id': 'p2', 'name': '项目二', 'prefix': 'P2', 'source_root': str(src2.parent)})
        bank['experiences'] = [{'id': 'exp1', 'kind': 'internship', 'name': '后端实习', 'prefix': 'SX', 'workspace_root': str(self.root)}]
        self.write('data/bank.json', bank)

        sha1 = hashlib.sha256(self.source.read_bytes()).hexdigest()
        sha2 = hashlib.sha256(src2.read_bytes()).hexdigest()
        questions = [
            {
                'title': '项目一如何做缓存', 'section': '项目', 'project_id': 'p', 'topic': '项目',
                'answer': '项目一通过 Service.cache 维护本地与远程缓存。',
                'followups': [{'q': '追问1', 'a': '答1'}, {'q': '追问2', 'a': '答2'}],
                'review': {
                    'search_keywords': ['项目一缓存', 'Service.cache', '缓存策略'], 'candidate_ids': [],
                    'decision': 'new', 'reason': '项目一新题', 'topic_reason': '项目题', 'status': 'verified',
                    'evidence': [{'path': str(self.source), 'symbol': 'Service.cache', 'sha256': sha1, 'note': '源码核验'}]
                }
            },
            {
                'title': '项目二如何调度任务', 'section': '项目', 'project_id': 'p2', 'topic': '项目',
                'answer': '项目二通过 Engine.run 调度核心任务。',
                'followups': [{'q': '追问1', 'a': '答1'}, {'q': '追问2', 'a': '答2'}],
                'review': {
                    'search_keywords': ['项目二调度', 'Engine.run', '任务调度'], 'candidate_ids': [],
                    'decision': 'new', 'reason': '项目二新题', 'topic_reason': '项目题', 'status': 'verified',
                    'evidence': [{'path': str(src2), 'symbol': 'Engine.run', 'sha256': sha2, 'note': '源码核验'}]
                }
            },
            {
                'title': '实习期间如何排查慢查询', 'section': '实习/正职', 'experience_id': 'exp1', 'topic': '实习/正职',
                'answer': '通过慢日志和索引下推排查优化。',
                'followups': [{'q': '追问1', 'a': '答1'}, {'q': '追问2', 'a': '答2'}],
                'review': {
                    'search_keywords': ['慢查询排查', '索引下推', '实习调优'], 'candidate_ids': [],
                    'decision': 'new', 'reason': '实习新题', 'topic_reason': '实习题', 'status': 'verified', 'evidence': []
                }
            }
        ]
        packet = {
            'workflow_version': 2,
            'source': {
                'name': '2026-12-09 某厂 一面', 'company': '某厂', 'role': '后端开发', 'round': '一面',
                'interview_date': '2026-12-09', 'raw_text': 'Q1\nQ2\nQ3'
            },
            'coverage': [
                {'text': 'Q1', 'question_indexes': [0]},
                {'text': 'Q2', 'question_indexes': [1]},
                {'text': 'Q3', 'question_indexes': [2]}
            ],
            'questions': questions
        }
        self.write('multi.json', packet)
        # Missing p2 fails authorization
        self.run_tool('import', str(self.root / 'multi.json'), '--project-interview', 'p', '--experience-interview', 'exp1', success=False)
        # Passing both projects (order independent preview_token) + experience succeeds (non-personal bank creation)
        preview = self.run_tool('import', str(self.root / 'multi.json'), '--project-interview', 'p2', '--project-interview', 'p', '--experience-interview', 'exp1', '--dry-run')
        token = preview.stdout.split('preview_token: ')[1].strip()
        self.run_tool('import', str(self.root / 'multi.json'), '--project-interview', 'p', '--project-interview', 'p2', '--experience-interview', 'exp1', '--preview-token', token)
        self.run_tool('finalize')
        updated = self.read('data/bank.json')
        self.assertEqual([q['id'] for q in updated['questions']], ['PJ-001', 'P2-001', 'SX-001'])
        # Now link those existing project/experience questions from a personal interview using per-question project/experience tags
        bad_personal = {
            'workflow_version': 2,
            'source': {'name': '2026-12-10 某厂 二面', 'company': '某厂', 'round': '二面', 'is_personal': True, 'raw_text': 'Q1\nQ2\nQ3'},
            'items': [
                {'raw_question': 'Q1', 'project_ids': [], 'linked_question_ids': ['PJ-001']},
            ]
        }
        self.write('bad-pi-proj.json', bad_personal)
        self.run_tool('import', str(self.root / 'bad-pi-proj.json'), '--personal', success=False)
        good_personal = {
            'workflow_version': 2,
            'source': {'name': '2026-12-10 某厂 二面', 'company': '某厂', 'round': '二面', 'is_personal': True, 'raw_text': 'Q1\nQ2\nQ3'},
            'items': [
                {'raw_question': 'Q1', 'project_ids': ['p'], 'linked_question_ids': ['PJ-001']},
                {'raw_question': 'Q2', 'project_ids': ['p2'], 'linked_question_ids': ['P2-001']},
                {'raw_question': 'Q3', 'experience_ids': ['exp1'], 'linked_question_ids': ['SX-001']},
            ]
        }
        self.write('good-pi-proj.json', good_personal)
        self.run_tool('import', str(self.root / 'good-pi-proj.json'), '--personal')
        self.run_tool('finalize')
        final_bank = self.read('data/bank.json')
        self.assertEqual(len(final_bank['questions']), 3)
        self.assertEqual(final_bank['personal_interviews'][0]['project_ids'], ['p', 'p2'])
        self.assertEqual(final_bank['personal_interviews'][0]['experience_ids'], ['exp1'])
        self.assertEqual(final_bank['personal_interviews'][0]['items'][0]['project_ids'], ['p'])
        self.assertEqual(final_bank['questions'][0]['personal_seen_in'], ['2026-12-10 某厂 二面'])

    def test_stub_raw_text_rejected_and_tampered_external_raw_blocks_finalize(self):
        self.write('packet.json', {
            'workflow_version': 2,
            'source': {'name': '2026-12-19 字节 一面', 'company': '字节跳动', 'raw_text': '字节一面 10 题，题库整理见 questions'},
            'coverage': [{'text': '题库整理见 questions', 'question_indexes': [0]}],
            'questions': [{'title': '缓存穿透', 'section': '八股', 'topic': 'Redis', 'answer': '空值+布隆。',
                           'review': {'search_keywords': ['缓存', '穿透', '布隆'], 'candidate_ids': [], 'decision': 'new', 'reason': '新题', 'topic_reason': 'Redis', 'status': 'verified', 'evidence': []}}],
        })
        self.run_tool('import', str(self.root / 'packet.json'), '--dry-run', success=False)
        self.packet()
        self.run_tool('import', str(self.root / 'packet.json'))
        raw_md = next((self.root / '面经/原文').glob('*.md'))
        raw_md.write_text('被篡改的原文', encoding='utf-8')
        self.run_tool('finalize', success=False)

    def test_export_interviews_by_company_and_compact_storage(self):
        self.write('data/bank.json', {
            'projects': [],
            'questions': [
                {'id': 'BG-001', 'title': '缓存穿透', 'section': '八股', 'topic': 'Redis', 'answer': '空值加布隆。', 'seen_in': ['2026-12-18 WXG 微信支付一面']},
                {'id': 'BG-002', 'title': '旧缓存题', 'section': '八股', 'topic': 'Redis', 'answer': '旧答案', 'status': 'deprecated', 'deprecated_reason': '2026-12-19 并入 BG-001（合并）。'},
            ],
            'interviews': [],
        })
        raw_a = '1. 缓存穿透怎么处理？\n2. 自我介绍'
        rec_dir = self.root / '面经/导入记录'
        rec_dir.mkdir(parents=True, exist_ok=True)
        for fname in ('20261218-100000.json', '20261218-100500.json'):
            (rec_dir / fname).write_text(json.dumps({
                'workflow_version': 2,
                'source': {'name': '2026-12-18 WXG 微信支付一面', 'company': 'WXG', 'interview_date': '2026-12-18', 'round': '一面', 'raw_text': raw_a},
                'question_ids': ['BG-002'],
                'coverage': [{'text': '1. 缓存穿透怎么处理？', 'question_indexes': [0]}, {'text': '2. 自我介绍', 'question_indexes': [], 'skipped': True, 'reason': '寒暄'}],
                'reviews': [{'question_id': 'BG-002', 'review': {'status': 'verified'}}],
            }, ensure_ascii=False), encoding='utf-8')
        bak_dir = self.root / 'data/backups'
        bak_dir.mkdir(parents=True, exist_ok=True)
        (bak_dir / 'bank-old.json').write_text('{"schema_version":1,"projects":[],"questions":[]}', encoding='utf-8')

        self.run_tool('compact-storage', '--dry-run')
        self.assertEqual(len(list(rec_dir.glob('*.json'))), 2)
        self.run_tool('compact-storage')
        self.assertEqual(len(list(rec_dir.glob('*.json'))), 1)
        self.assertTrue((self.root / '面经/原文/2026-12-18 WXG 微信支付一面.md').exists())
        self.assertFalse((bak_dir / 'bank-old.json').exists())
        self.assertTrue((bak_dir / 'bank-old.json.gz').exists())

        out_dir = self.root / 'exported'
        self.run_tool('export-interviews', '--out', str(out_dir), '--with-answers')
        idx = json.loads((out_dir / 'index.json').read_text(encoding='utf-8'))
        self.assertEqual(idx['total_interviews'], 1)
        self.assertEqual(idx['companies'][0]['company'], '腾讯')
        comp_json = json.loads((out_dir / 'by-company/腾讯.json').read_text(encoding='utf-8'))
        self.assertEqual(comp_json['interviews'][0]['raw_text'], raw_a)
        self.assertEqual(comp_json['interviews'][0]['linked_question_ids'], ['BG-001'])
        self.assertEqual(comp_json['interviews'][0]['questions'][0]['linked_question_ids'], ['BG-001'])
        self.assertTrue((out_dir / 'by-company/腾讯.md').exists())

    def test_content_level_duplicate_interview_gate_and_allow_similar(self):
        self.write('data/bank.json', {
            'projects': [],
            'questions': [
                {'id': 'BG-001', 'title': 'Kafka 如何保证消息不丢失与幂等', 'section': '八股', 'topic': 'Kafka', 'answer': '生产者确认、Broker 多副本、消费者手动提交加唯一键幂等。'},
            ],
            'interviews': [],
        })

        def make_pkt(name, company, raw, cov_text):
            return {
                'workflow_version': 2,
                'source': {'name': name, 'company': company, 'raw_text': raw},
                'coverage': [{'text': cov_text, 'question_indexes': [0]}],
                'questions': [{
                    'id': 'BG-001',
                    'review': {'search_keywords': ['Kafka', '幂等', '消息丢失'], 'candidate_ids': ['BG-001'], 'decision': 'match', 'reason': '匹配已有题', 'topic_reason': '消息队列考点', 'evidence': [], 'status': 'verified'},
                }],
            }

        raw_orig = (
            '2026-09-10 阿里巴巴 阿里-研发工程师JAVA-一面\n'
            '1. ReAct 和 Plan 模式有什么区别；\n'
            '2. 讲讲 MCP 工具，怎么实现；\n'
            '3. 多 Agent 协作时，怎么处理 Worktree 冲突；\n'
            '4. Kafka 怎么保证消息投递成功与幂等顺序；\n'
            '5. 线程池有哪些核心参数，分别是什么含义；\n'
            '6. 讲讲 Java 里 HashMap 的底层结构；\n'
            '7. Redis 的过期删除策略和持久化策略；\n'
            '8. 分布式锁怎么实现一人一单，主从切换锁丢失怎么办；'
        )
        p1 = str(self.root / 'p1.json')
        p_exact = str(self.root / 'p_exact.json')
        p_para = str(self.root / 'p_para.json')
        p_sub = str(self.root / 'p_sub.json')
        p_diff = str(self.root / 'p_diff.json')
        self.write('p1.json', make_pkt('2026-09-10 阿里巴巴 一面', '阿里巴巴', raw_orig, 'Kafka 怎么保证消息投递成功与幂等顺序'))
        out = self.run_tool('import', p1, '--dry-run').stdout
        tok = [line.split('preview_token: ')[1].strip() for line in out.splitlines() if 'preview_token:' in line][0]
        self.run_tool('import', p1, '--preview-token', tok)
        self.run_tool('finalize')

        # 1. Identical body under different name & header -> blocked
        raw_same_body = raw_orig.replace('2026-09-10 阿里巴巴 阿里-研发工程师JAVA-一面', '## 阿里巴巴 · 2026-09-12 · 后端一面')
        self.write('p_exact.json', make_pkt('2026-09-12 阿里巴巴 后端一面', '阿里巴巴', raw_same_body, 'Kafka 怎么保证消息投递成功与幂等顺序'))
        err = self.run_tool('import', p_exact, '--dry-run', success=False).stderr
        self.assertIn('检测到疑似重复面经', err)
        self.assertIn('精准同正文', err)

        # 2. Paraphrased rewrite (怎么 -> 如何, stripped filler) -> blocked
        raw_para = (
            '面试岗位：阿里巴巴集团 后端开发岗\n'
            '- 来源：https://www.nowcoder.com/discuss/123456\n'
            'ReAct 和 Plan 模式有什么区别？\n'
            'MCP 工具如何实现？\n'
            '多 Agent 协作时如何处理 Worktree 冲突？\n'
            'Kafka 如何保证消息投递成功与幂等顺序？\n'
            '线程池有哪些核心参数，含义分别是什么？\n'
            'HashMap 的底层结构是什么？\n'
            'Redis 的过期删除和持久化策略有哪些？\n'
            '如何使用分布式锁实现一人一单，主从切换锁丢失如何处理？'
        )
        self.write('p_para.json', make_pkt('2026-09-10 阿里巴巴 后端开发一面', '阿里巴巴', raw_para, 'Kafka 如何保证消息投递成功与幂等顺序'))
        err_para = self.run_tool('import', p_para, '--dry-run', success=False).stderr
        self.assertIn('检测到疑似重复面经', err_para)

        # 3. Truncated subset -> blocked
        raw_sub = '\n'.join(raw_orig.splitlines()[:5])
        self.write('p_sub.json', make_pkt('2026-09-15 阿里巴巴 节选', '阿里巴巴', raw_sub, 'Kafka 怎么保证消息投递成功与幂等顺序'))
        self.assertIn('检测到疑似重复面经', self.run_tool('import', p_sub, '--dry-run', success=False).stderr)

        # 4. Distinct interview sharing templated metadata headers -> NOT falsely blocked
        raw_distinct = (
            '- 公司：阿里巴巴\n- 岗位：Java 后端\n- 招聘类型：实习\n'
            '- 来源：https://www.nowcoder.com/discuss/999999\n'
            '1. Kafka 怎么保证消息投递成功与幂等顺序？\n'
            '2. MySQL B+ 树和红黑树相比在磁盘 IO 上有什么优势？\n'
            '3. InnoDB 的间隙锁在可重复读隔离级别下如何防止幻读？\n'
            '4. TCP 四次挥手 TIME_WAIT 状态为什么需要等待 2MSL？\n'
            '5. JVM G1 收集器的 Mixed GC 触发条件和 Remembered Set 作用？\n'
            '6. Spring 循环依赖为什么需要三级缓存而不是二级缓存？'
        )
        self.write('p_diff.json', make_pkt('2026-09-18 阿里巴巴 二面', '阿里巴巴', raw_distinct, 'Kafka 怎么保证消息投递成功与幂等顺序'))
        self.run_tool('import', p_diff, '--dry-run')

        # 5. --allow-similar escape hatch binds to preview_token
        allow_out = self.run_tool('import', p_para, '--dry-run', '--allow-similar').stdout
        allow_tok = [line.split('preview_token: ')[1].strip() for line in allow_out.splitlines() if 'preview_token:' in line][0]
        self.run_tool('import', p_para, '--preview-token', allow_tok, success=False)
        self.run_tool('import', p_para, '--preview-token', allow_tok, '--allow-similar')
        self.run_tool('finalize')

        # 6. Idempotent re-import of the same source.name still works
        self.run_tool('import', p1, '--dry-run')

    def test_question_followup_alias_and_deprecated_dedup_gates(self):
        self.write('data/bank.json', {
            'projects': [],
            'questions': [
                {
                    'id': 'BG-001', 'title': 'Redis 缓存穿透怎么解决？', 'section': '八股', 'topic': 'Redis',
                    'answer': '空值缓存配合布隆过滤器拦截不存在的 key。',
                    'aliases': ['共享别名测试题干'],
                    'followups': [{'q': '布隆过滤器误判了怎么办？', 'a': '调大位数组与哈希函数数量，并在下游回源兜底。'}],
                },
                {
                    'id': 'BG-002', 'title': '缓存击穿和雪崩有什么区别？', 'section': '八股', 'topic': 'Redis',
                    'answer': '击穿是单个热点 key 过期，雪崩是大面积同时过期。',
                },
                {
                    'id': 'BG-003', 'title': '废弃旧题原问法', 'section': '八股', 'topic': 'Redis',
                    'answer': '旧答案', 'status': 'deprecated',
                    'aliases': ['共享别名测试题干'],
                    'deprecated_reason': '2026-12-19 并入 BG-001（合并）。',
                },
            ],
            'interviews': [],
        })

        def rev(decision, cands, reason='检索后核验'):
            return {'search_keywords': ['Redis', '缓存', '布隆'], 'candidate_ids': cands, 'decision': decision, 'reason': reason, 'topic_reason': '缓存考点', 'evidence': [], 'status': 'verified'}

        def pkt(fname, sname, raw, q_item):
            p = str(self.root / fname)
            self.write(fname, {
                'workflow_version': 2,
                'source': {'name': sname, 'company': '字节跳动', 'raw_text': raw},
                'coverage': [{'text': raw, 'question_indexes': [0]}],
                'questions': [q_item],
            })
            return p

        # 1. Paraphrased new question colliding with active title -> blocked
        p1 = pkt('q1.json', '2026-12-20 字节 一面', 'Redis 缓存穿透如何处理？', {
            'title': 'Redis 缓存穿透如何处理？', 'section': '八股', 'topic': 'Redis',
            'answer': '缓存空值加布隆过滤器。', 'review': rev('new', ['BG-001']),
        })
        err1 = self.run_tool('import', p1, '--dry-run', success=False).stderr
        self.assertIn('BG-001', err1)
        self.assertIn('主干', err1)

        # 2. New question colliding with existing active card's followup -> blocked
        p2 = pkt('q2.json', '2026-12-20 字节 二面', '布隆过滤器误判了怎么处理？', {
            'title': '布隆过滤器误判了怎么处理？', 'section': '八股', 'topic': 'Redis',
            'answer': '增大位图容量并兜底查库。', 'review': rev('new', ['BG-001']),
        })
        err2 = self.run_tool('import', p2, '--dry-run', success=False).stderr
        self.assertIn('BG-001', err2)
        self.assertIn('追问', err2)

        # 3a. merge_followups skips synonym-duplicate & title-repeating followup, keeps genuine new one
        p3 = pkt('q3.json', '2026-12-20 字节 三面', 'Redis 缓存穿透怎么解决？布隆过滤器误判如何处理？布隆过滤器怎么删除元素？', {
            'id': 'BG-001', 'merge_followups': True,
            'followups': [
                {'q': 'Redis 缓存穿透如何解决？', 'a': '复述主干应跳过。'},
                {'q': '布隆过滤器误判了如何处理？', 'a': '同义重复应跳过。'},
                {'q': '布隆过滤器不支持删除元素怎么处理？', 'a': '使用 Counting Bloom Filter 或定时重建。'},
            ],
            'review': rev('match', ['BG-001']),
        })
        out3 = self.run_tool('import', p3, '--dry-run').stdout
        tok3 = [ln.split('preview_token: ')[1].strip() for ln in out3.splitlines() if 'preview_token:' in ln][0]
        self.run_tool('import', p3, '--preview-token', tok3)
        self.run_tool('finalize')
        bank_after = self.read('data/bank.json')
        bg1 = [q for q in bank_after['questions'] if q['id'] == 'BG-001'][0]
        self.assertEqual(len(bg1['followups']), 2)
        self.assertEqual(bg1['followups'][1]['q'], '布隆过滤器不支持删除元素怎么处理？')

        # 3b. Non-merge duplicate followups & followup exact-matching another active card title -> blocked
        p3b = pkt('q3b.json', '2026-12-21 美团 一面', 'Redis 持久化机制怎么选？', {
            'title': 'Redis 持久化机制怎么选？', 'section': '八股', 'topic': 'Redis',
            'answer': 'RDB 适合快速恢复，AOF 丢数据少，生产常混合持久化。',
            'followups': [
                {'q': 'AOF 重写期间新写入怎么处理？', 'a': '通过重写缓冲区追加。'},
                {'q': 'AOF 重写期间新写入如何解决？', 'a': '同义重复。'},
            ],
            'review': rev('new', []),
        })
        self.assertIn('高度重复', self.run_tool('import', p3b, '--dry-run', success=False).stderr)

        p3c = pkt('q3c.json', '2026-12-21 美团 二面', 'Redis 持久化与击穿雪崩', {
            'title': 'Redis 持久化机制怎么选？', 'section': '八股', 'topic': 'Redis',
            'answer': 'RDB 与 AOF 混合持久化。',
            'followups': [{'q': '缓存击穿和雪崩有何区别？', 'a': '与 BG-002 重复。'}],
            'review': rev('new', []),
        })
        self.assertIn('BG-002', self.run_tool('import', p3c, '--dry-run', success=False).stderr)

        # 3d. Cross-question followup paraphrasing another active card title or followup -> blocked
        p3d = pkt('q3d.json', '2026-12-21 美团 三面', 'Redis 持久化与缓存击穿雪崩差异', {
            'title': 'Redis 持久化机制怎么选？', 'section': '八股', 'topic': 'Redis',
            'answer': 'RDB 与 AOF 混合持久化。',
            'followups': [{'q': '缓存击穿和缓存雪崩有什么区别？', 'a': '与 BG-002 主干高度重合。'}],
            'review': rev('new', []),
        })
        self.assertIn('BG-002', self.run_tool('import', p3d, '--dry-run', success=False).stderr)

        p3e = pkt('q3e.json', '2026-12-21 美团 四面', '缓存击穿雪崩与布隆过滤器误判', {
            'id': 'BG-002', 'merge_followups': True,
            'followups': [{'q': '布隆过滤器误判了如何处理？', 'a': '与 BG-001 追问高度重合。'}],
            'review': rev('match', ['BG-002']),
        })
        err3e = self.run_tool('import', p3e, '--dry-run', success=False).stderr
        self.assertIn('BG-001', err3e)
        self.assertIn('追问', err3e)

        # 4. Cross-question aliases collision -> blocked
        p4 = pkt('q4.json', '2026-12-21 腾讯 一面', '缓存击穿和雪崩', {
            'id': 'BG-002', 'aliases': ['Redis 缓存穿透如何解决？'],
            'review': rev('match', ['BG-002']),
        })
        self.assertIn('BG-001', self.run_tool('import', p4, '--dry-run', success=False).stderr)

        # 5. Deprecated card blocked with active redirect; active+deprecated shared alias resolves cleanly to active BG-001
        p5a = pkt('q5a.json', '2026-12-21 阿里 一面', '废弃旧题原问法', {
            'id': 'BG-003', 'review': rev('match', ['BG-003']),
        })
        err5a = self.run_tool('import', p5a, '--dry-run', success=False).stderr
        self.assertIn('BG-003 已废弃', err5a)
        self.assertIn('BG-001', err5a)

        p5b = pkt('q5b.json', '2026-12-21 阿里 二面', '废弃旧题原问法', {
            'title': '废弃旧题原问法', 'section': '八股', 'topic': 'Redis',
            'answer': '答案', 'review': rev('new', []),
        })
        self.assertIn('BG-001', self.run_tool('import', p5b, '--dry-run', success=False).stderr)

        p5c = pkt('q5c.json', '2026-12-21 阿里 三面', '共享别名测试题干', {
            'title': '共享别名测试题干', 'review': rev('match', ['BG-001']),
        })
        self.run_tool('import', p5c, '--dry-run')

        # 6. --allow-similar overrides similarity gate
        self.run_tool('import', p2, '--dry-run', '--allow-similar')

    def test_followup_seen_in_and_personal_seen_in_tracking(self):
        self.packet()
        self.run_tool('import', str(self.root / 'packet.json'))
        self.run_tool('finalize')
        qid = self.read('data/bank.json')['questions'][0]['id']

        p2 = {
            'workflow_version': 2,
            'source': {'name': '2026-11-03 阿里 一面', 'company': '阿里', 'raw_text': '空值缓存的 TTL 一般设多久？'},
            'coverage': [{'text': '空值缓存的 TTL 一般设多久？', 'question_indexes': [0]}],
            'questions': [{
                'id': qid, 'merge_followups': True,
                'followups': [{'q': '空值缓存的 TTL 一般设多久？', 'a': '通常 1-5 分钟短 TTL，防止占满内存。'}],
                'review': {'search_keywords': ['缓存穿透', '空值', 'TTL'], 'candidate_ids': [qid], 'decision': 'match', 'reason': '追问补充', 'topic_reason': '保留 Redis', 'status': 'verified', 'evidence': []}
            }]
        }
        self.write('p2.json', p2)
        self.run_tool('import', str(self.root / 'p2.json'))
        self.run_tool('finalize')
        fu = self.read('data/bank.json')['questions'][0]['followups'][0]
        self.assertEqual(fu['seen_in'], ['2026-11-03 阿里 一面'])

        p3 = {
            'workflow_version': 2,
            'source': {'name': '2026-11-04 腾讯 一面', 'company': '腾讯', 'raw_text': '空值缓存过期时间怎么定？'},
            'coverage': [{'text': '空值缓存过期时间怎么定？', 'question_indexes': [0]}],
            'questions': [{
                'id': qid, 'hit_followups': ['空值缓存的 TTL 一般设多久？'],
                'review': {'search_keywords': ['缓存穿透', '空值', 'TTL'], 'candidate_ids': [qid], 'decision': 'match', 'reason': '命中已有追问', 'topic_reason': '保留 Redis', 'status': 'verified', 'evidence': []}
            }]
        }
        self.write('p3.json', p3)
        self.run_tool('import', str(self.root / 'p3.json'))
        self.run_tool('finalize')
        fu = self.read('data/bank.json')['questions'][0]['followups'][0]
        self.assertEqual(fu['seen_in'], ['2026-11-03 阿里 一面', '2026-11-04 腾讯 一面'])

        p4 = {
            'workflow_version': 2,
            'source': {'name': '2026-11-05 字节 一面', 'company': '字节', 'is_personal': True, 'project_review_status': 'confirmed', 'raw_text': '空值缓存 TTL 怎么设？'},
            'items': [{'id': 'item-1', 'raw_question': '空值缓存 TTL 怎么设？', 'linked_question_ids': [qid], 'linked_followups': [{'question_id': qid, 'q': '空值缓存的 TTL 一般设多久？'}]}]
        }
        self.write('p4.json', p4)
        self.run_tool('import', str(self.root / 'p4.json'), '--personal')
        self.run_tool('finalize')
        q_after = self.read('data/bank.json')['questions'][0]
        self.assertIn('2026-11-05 字节 一面', q_after['personal_seen_in'])
        self.assertIn('2026-11-05 字节 一面', q_after['seen_in'])
        self.assertEqual(q_after['followups'][0]['personal_seen_in'], ['2026-11-05 字节 一面'])
        self.assertEqual(len(q_after['followups'][0]['seen_in']), 3)


class SkillInstallTests(unittest.TestCase):
    def test_install_backs_up_workflow_preserves_personal_data_and_is_idempotent(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / 'library'; (root / 'data').mkdir(parents=True)
            (root / 'data/bank.json').write_text('{"personal": "题库原样保留"}')
            (root / 'data/coach-config.json').write_text('{"memorize_dir":"自定义"}')
            (root / '练习记录').mkdir(); (root / '练习记录/history.json').write_text('历史原样保留')
            (root / 'AGENT.md').write_text('个人旧版规则')
            before = {p.relative_to(root):p.read_bytes() for p in root.rglob('*') if p.is_file() and p.name != 'AGENT.md'}
            skills = Path(temp) / 'skills'
            cmd = [sys.executable, str(Path(__file__).resolve().parents[1] / 'install-interview-skill.py'), '--library', str(root), '--skills-dir', str(skills)]
            result = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            link = skills / 'way2offer-import'
            self.assertEqual(link.resolve(), (root / '.agents/skills/way2offer-import').resolve())
            self.assertTrue((link / 'SKILL.md').is_file())
            self.assertTrue((link / 'agents/openai.yaml').is_file())
            bootstrap_link = skills / 'way2offer-project-bootstrap'
            self.assertEqual(bootstrap_link.resolve(), (root / '.agents/skills/way2offer-project-bootstrap').resolve())
            self.assertTrue((bootstrap_link / 'SKILL.md').is_file())
            self.assertTrue((bootstrap_link / 'profiles/backend.md').is_file())
            self.assertTrue((bootstrap_link / 'agents/openai.yaml').is_file())
            self.assertTrue((root / 'schemas/project-docs.schema.json').is_file())
            self.assertTrue((root / 'templates/项目学习文档模板.md').is_file())
            cursor_rule = (root / '.cursor/rules/interview.mdc').read_text(encoding='utf-8')
            self.assertIn('way2offer-import', cursor_rule)
            self.assertIn('way2offer-project-bootstrap', cursor_rule)
            self.assertNotIn('CommitDay', cursor_rule)
            backups = list((root / '.workflow-backups').iterdir())
            self.assertEqual(len(backups), 1)
            self.assertEqual((backups[0] / 'AGENT.md').read_text(), '个人旧版规则')
            result = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(len(list((root / '.workflow-backups').iterdir())), 1)
            for relative, content in before.items():
                self.assertEqual((root / relative).read_bytes(), content)

    def test_install_does_not_replace_an_unrelated_skill(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / 'library'; (root / 'data').mkdir(parents=True)
            (root / 'data/bank.json').write_text('{}')
            (root / 'AGENT.md').write_text('原规则')
            skills = Path(temp) / 'skills'; (skills / 'way2offer-import').mkdir(parents=True)
            result = subprocess.run([sys.executable, str(Path(__file__).resolve().parents[1] / 'install-interview-skill.py'), '--library', str(root), '--skills-dir', str(skills)], capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual((root / 'AGENT.md').read_text(), '原规则')
            self.assertFalse((root / '.workflow-backups').exists())

    def test_experience_bank_docs_and_import_attribution(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / 'lib'
            shutil.copytree(TEMPLATES, root)
            (root / 'data').mkdir(exist_ok=True)
            (root / 'data/coach-config.json').write_text(json.dumps({"high_freq_min_seen": 3, "priority_tag": "重点高频", "count_project_seen_in": True}), encoding='utf-8')
            bank = {
                "schema_version": 1,
                "projects": [{"id": "p1", "name": "示例项目", "prefix": "P1"}],
                "experiences": [{"id": "exp-intern", "name": "XX实习", "kind": "internship", "prefix": "SX1"}],
                "questions": [],
                "interviews": []
            }
            (root / 'data/bank.json').write_text(json.dumps(bank, ensure_ascii=False), encoding='utf-8')
            (root / '实习正职文档').mkdir(exist_ok=True)
            (root / '实习正职文档/XX实习复盘.md').write_text('# XX实习复盘\n', encoding='utf-8')
            exp_docs = {
                "schema_version": 1,
                "link_questions": True,
                "documents": [{
                    "id": "doc-sx1",
                    "experience_id": "exp-intern",
                    "title": "XX实习复盘",
                    "mode": "copied",
                    "stored_file": "XX实习复盘.md",
                    "added_at": "2026-12-05T15:30:00+08:00"
                }]
            }
            (root / 'data/experience-docs.json').write_text(json.dumps(exp_docs, ensure_ascii=False), encoding='utf-8')
            val = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'validate'], capture_output=True, text=True)
            self.assertEqual(val.returncode, 0, val.stdout + val.stderr)
            self.assertIn('1 实习/正职', val.stdout)
            self.assertIn('1 份实习/正职文档', val.stdout)

            packet = {
                "workflow_version": 2,
                "source": {"name": "2026-12-05 示例一面", "company": "示例公司", "raw_text": "实习期间怎么降低召回延迟的？"},
                "coverage": [{"text": "实习期间怎么降低召回延迟的？", "question_indexes": [0]}],
                "questions": [{
                    "title": "实习期间如何降低召回链路延迟？",
                    "section": "实习/正职",
                    "experience_id": "exp-intern",
                    "topic": "性能优化",
                    "answer": "结论先行：通过本地缓存与批处理将 P99 降低 40%。",
                    "followups": [
                        {"q": "如何保证缓存一致性？", "a": "短 TTL 加变更异步失效。"},
                        {"q": "压测口径是什么？", "a": "峰值灰度 7 天监控均值。"}
                    ],
                    "review": {
                        "search_keywords": ["召回", "延迟", "性能优化"],
                        "candidate_ids": [],
                        "decision": "new",
                        "reason": "实习新题",
                        "topic_reason": "属于性能优化",
                        "status": "verified",
                        "evidence": []
                    }
                }]
            }
            pkt_path = root / 'packet.json'
            pkt_path.write_text(json.dumps(packet, ensure_ascii=False), encoding='utf-8')
            # Without --experience-interview, must reject.
            bad = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'import', str(pkt_path), '--dry-run'], capture_output=True, text=True)
            self.assertNotEqual(bad.returncode, 0)
            # With --experience-interview, dry-run and real import succeed.
            dry = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'import', str(pkt_path), '--dry-run', '--experience-interview', 'exp-intern'], capture_output=True, text=True)
            self.assertEqual(dry.returncode, 0, dry.stdout + dry.stderr)
            token = [line.split('preview_token:', 1)[1].strip() for line in dry.stdout.splitlines() if 'preview_token:' in line][0]
            real = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'import', str(pkt_path), '--preview-token', token, '--experience-interview', 'exp-intern'], capture_output=True, text=True)
            self.assertEqual(real.returncode, 0, real.stdout + real.stderr)
            updated = json.loads((root / 'data/bank.json').read_text(encoding='utf-8'))
            self.assertEqual(updated['questions'][0]['id'], 'SX1-001')
            self.assertEqual(updated['questions'][0]['section'], '实习/正职')
            self.assertEqual(updated['questions'][0]['experience_id'], 'exp-intern')

    def test_validate_doc_question_coverage_warn_and_strict(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / 'lib'
            shutil.copytree(TEMPLATES, root)
            (root / 'data').mkdir(exist_ok=True)
            bank = {
                "schema_version": 1,
                "projects": [{"id": "p1", "name": "DemoProj", "prefix": "DP"}],
                "questions": [
                    {"id": "DP-010", "display_number": 1, "section": "项目", "project_id": "p1", "title": "Q1", "answer": "A1", "seen_in": [], "followups": [{"q": "f1", "a": "a1"}, {"q": "f2", "a": "a2"}]},
                    {"id": "DP-011", "display_number": 2, "section": "项目", "project_id": "p1", "title": "Q2", "answer": "A2", "seen_in": [], "followups": [{"q": "f1", "a": "a1"}, {"q": "f2", "a": "a2"}]},
                    {"id": "DP-012", "display_number": 3, "section": "项目", "project_id": "p1", "title": "Q3", "answer": "A3", "seen_in": [], "status": "deprecated", "followups": [{"q": "f1", "a": "a1"}, {"q": "f2", "a": "a2"}]}
                ],
                "interviews": []
            }
            (root / 'data/bank.json').write_text(json.dumps(bank, ensure_ascii=False), encoding='utf-8')
            (root / '项目文档').mkdir(exist_ok=True)
            doc_path = root / '项目文档/demo.md'
            doc_path.write_text('# DemoProj\n\n> 📌 **面试呼应 `DP-001`**\n> 📌 **面试呼应 `DP-003`**\n', encoding='utf-8')
            pdocs = {
                "schema_version": 1,
                "link_questions": True,
                "documents": [{"id": "d1", "project_id": "p1", "title": "DemoProj", "mode": "copied", "stored_file": "demo.md", "added_at": "2026-12-06T18:00:00+08:00"}]
            }
            (root / 'data/project-docs.json').write_text(json.dumps(pdocs, ensure_ascii=False), encoding='utf-8')

            warn = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'validate'], capture_output=True, text=True)
            self.assertEqual(warn.returncode, 0, warn.stdout + warn.stderr)
            self.assertIn('DP-002', warn.stdout)
            self.assertIn('DP-003', warn.stdout)

            strict = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'validate', '--check-doc-coverage'], capture_output=True, text=True)
            self.assertNotEqual(strict.returncode, 0)
            self.assertIn('DP-002', strict.stderr)
            self.assertIn('DP-003', strict.stderr)

            doc_path.write_text('# DemoProj\n\n> 📌 **面试呼应 `DP-001`**\n\n### 4. 项目通用问题\n\n- `DP-002`：通用高阶题\n', encoding='utf-8')
            ok = subprocess.run([sys.executable, str(root / 'tools/library.py'), 'validate', '--check-doc-coverage'], capture_output=True, text=True)
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
            self.assertNotIn('⚠️', ok.stdout)

if __name__ == '__main__':
    unittest.main()
