"""Archive committed-state evidence and the agreed concise report wording."""
import csv
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
with (ROOT / 'data/exclusion_753_verification.csv').open(encoding='utf-8', newline='') as f:
    v = json.loads(next(csv.DictReader(f))['verification'])
payload_path = ROOT / 'data/exclusion_753_payload.json'
p = json.loads(payload_path.read_text(encoding='utf-8'))
assert hashlib.sha256(payload_path.read_bytes()).hexdigest() == v['payload_sha256']
assert v['deleted']['movies'] == 753
assert v['committed_total_movies'] == 9951
assert v['committed_target_movies_remaining'] == v['committed_missing_descriptions'] == 0
assert v['committed_new_movies'] == 1500
assert v['all_retained_rows_and_unrelated_tables_unchanged'] is True
assert set(v['deleted_ids']) == {m['movieid'] for m in p['movies']}
assert v['reason_counts'] == p['counts']
(ROOT / 'data/exclusion_753_verification.json').write_text(json.dumps(v, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')

wording = ('核对过程中发现，原始数据存在个别不同版本信息混合等错误。另有753条旧电影记录尚未获得充分、无冲突的外部身份确认：'
           '525条匹配证据不足，201条未找到符合匹配规则且有简介的候选，9条存在多个候选，18条涉及外部编号配对冲突。'
           '为控制整体数据质量，本项目将这753条记录及其电影别名、演职员关联从工作库中删除，并保留删除前备份。'
           '最终使用8451部旧电影和1500部新增电影，共9951部。')
notes = f'''753部旧电影排除说明（已执行，报告正文待统一修改）

报告待用文字：
{wording}

口径说明：
1. 上述数量按最终匹配/复用状态分组，四类互斥，合计753。
2. 已发现的原始记录错误是个别版本信息混合等问题，不代表753条全部已证实错误。
3. 201条未找到“符合匹配规则且有简介的候选”，不代表公开资料中不存在这部电影或简介。
4. 18条是9组外部编号配对冲突，其中既有原始记录重复，也有Assignment 4匹配错误；不能全部归因于原始数据错误。
5. 个别抽查记录可以查到可靠公开资料；本次按用户确定的范围，将整个尚未接受可靠映射的753条集合排除。

实际执行：
数据库：project2；工作表：public.movies及相关credits、alt_titles。
删除前电影：10704（旧9204＋新1500）。
删除电影：753；删除演职员关联：{v['deleted']['credits']}；删除电影别名：{v['deleted']['alt_titles']}。
删除后电影：9951（旧8451＋新1500）；人员：21013；演职员关联：53543；电影别名：3234。
删除后电影简介非空：9951；外部编号：19893；电影题材关联：3967。
原人员记录保留；所有保留行及其他表逐表双向比较不变；新增1500部完整保留。
执行时间：{v['verified_at']}。
数据快照schema：{v['backup_schema']}（完整public表数据，额外保存排除名单、授权说明和验证结果）。
源filmdb数据库、Assignment 4及桌面原始SQL未在本次操作中修改。

复现顺序：原始SQL导入project2 → 03_import_tmdb_1500.sql → 06_adjust_and_reuse_ass4.sql → 10_exclude_unresolved_753.sql → 11_verify_exclusion.sql。
历史导入/调整核验文件反映对应阶段；当前状态见exclusion_753_verification.json。
排除脚本防止重复执行；如需恢复，应从上述快照恢复名单对应的movies、credits、alt_titles等数据，不要直接重跑初始导入。
'''
(ROOT / 'data/753部旧电影排除说明.txt').write_text(notes, encoding='utf-8')

inventory_path = ROOT / 'data/unresolved_753_status_list.json'
inventory = json.loads(inventory_path.read_text(encoding='utf-8'))
inventory['exclusion'] = {'executed': True, 'database': 'project2', 'at': v['verified_at'],
    'backup_schema': v['backup_schema'], 'verification': 'exclusion_753_verification.json',
    'note': '匹配分类是删除前的审计状态；名单中753部现已从本次project2工作库删除。'}
for movie in inventory['movies']:
    movie['deletion_status'] = '已从project2工作库删除；删除前数据已备份'
    movie['description_status'] = '删除前尚未填入project2'
    movie['external_id_status'] = '删除前尚未写入可靠的映射'
inventory_path.write_text(json.dumps(inventory, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')

pending_path = ROOT / 'data/pending_report_notes.json'
pending = json.loads(pending_path.read_text(encoding='utf-8'))
pending['verified_changes']['old_movies_without_description'] = 0
pending['verified_changes']['old_movies_retained'] = 8451
pending['verified_changes']['original_movies_excluded'] = 753
pending['verified_changes']['current_total_movies'] = 9951
pending['pending_review']['note'] = 'The complete 753-row unresolved/conflict set was excluded from project2 by user authorization on 2026-12-03. Historical matching conflicts remain documented; no changes to Assignment 4.'
pending['backups'].append(v['backup_schema'])
pending['current_state_evidence'] = 'data/exclusion_753_verification.json'
pending['agreed_exclusion_wording'] = wording
pending['exclusion_notes'] = 'data/753部旧电影排除说明.txt'
pending_path.write_text(json.dumps(pending, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
assert hashlib.sha256((ROOT / 'report.md').read_bytes()).hexdigest() == 'c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'
print(json.dumps({'verified': True, 'deleted': v['deleted'], 'after': v['after'], 'report_held_for_consolidation': True}, ensure_ascii=False))
