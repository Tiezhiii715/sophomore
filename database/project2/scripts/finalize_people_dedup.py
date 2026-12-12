import csv, hashlib, json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
report = ROOT / 'report.md'
assert hashlib.sha256(report.read_bytes()).hexdigest() == 'c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'
with (ROOT / 'data/people_dedup_verification_20261204.csv').open(encoding='utf-8', newline='') as f:
    result = json.loads(next(csv.DictReader(f))['verification'])
assert result['database'] == 'project2'
assert result['deleted_people'] == 195 and result['merge_groups'] == 190
assert result['deleted_imported_duplicates'] == 184 and result['deleted_original_duplicates'] == 11
assert result['people_now'] == 22359 and result['movies_now'] == 9951
assert result['deleted_person_ids_remaining'] == 0 and result['old_person_ids_still_referenced'] == 0
assert result['all_canonical_relationship_sets_preserved'] and result['unrelated_tables_unchanged']
assert result['before']['external_ids'] == result['after']['external_ids'] == 9721
assert result['after']['credits'] == 55703 and result['after']['aliases'] == 22235
assert [r['peopleid'] for r in result['charlie_kaufman_rows']] == [7363]
(ROOT / 'data/people_dedup_verification_20261204.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
notes_path = ROOT / 'data/pending_report_notes.json'
notes = json.loads(notes_path.read_text(encoding='utf-8'))
notes['verified_changes'].update(current_total_people=22359, current_total_credits=55703)
notes['current_state_evidence'] = 'data/people_dedup_verification_20261204.json'
backup = result['backup_schema']
if backup not in notes['backups']:
    notes['backups'].append(backup)
notes['people_deduplication'] = {
    'executed': True, 'evidence': 'data/people_dedup_verification_20261204.json',
    'notes': 'data/人员去重执行结果_20261204.txt', 'verified_groups': 190,
    'deleted_imported_duplicates': 184, 'deleted_original_duplicates': 11,
    'all_external_ids_preserved': True, 'all_canonical_relationship_sets_preserved': True,
    'same_display_name_groups_remaining': 21, 'unmerged_name_collision_review_cases': 19,
    'scope': 'Delete confirmed duplicate identities only; preserve homonyms and unresolved cases. No claim of independent identification of every person.'
}
notes_path.write_text(json.dumps(notes, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
text = '''人员去重执行结果（2026-12-04，project2）

已执行：190组确认属于同一人的记录合并，删除195条多余人员记录。
其中184条为本次导入流程新增的重复人员，11条为原库已有重复。
人员数22554 -> 22359；电影9951部保持不变。
演职员关系迁移至保留的人员编号；仅3条同一电影、同一人员、同一角色的重复关系合并，credits 55706 -> 55703。
人员外部编号9721条全部保留；别名迁移并保留被删除记录的姓名，22233 -> 22235。
Charlie Kaufman：保留原编号7363，删除重复编号16492，TMDB 202已关联至7363。
删除编号在人员表及演职员表中均不再出现；三个人员外键关联表无孤立引用。
迁移后的4张表与执行前计算的预期集合完全一致；其余17张public表与备份双向比较一致。
完整执行前数据备份：p2_before_people_dedup20261204（另含合并映射、证据和核验结果）。

判定依据：外部身份、官方姓名/别名、出生年及原库作品角色交叉核对；有冲突的个别身份附公开核实证据。
仅名字相同不作为删除依据。同名或别名碰撞但不是同一人的记录继续保留。
尚有21组完全同名显示值、19个候选碰撞复核项，二者统计口径不同，不等于仍有这些数量的重复人员。
未对每位人员独立完成身份核查，因此不声称全库人员已被证明绝无重复。
主报告按用户要求暂不修改；本文件及JSON保存本次实际结果。
'''
(ROOT / 'data/人员去重执行结果_20261204.txt').write_text(text, encoding='utf-8')
print(json.dumps({'verified': True, 'deleted': 195, 'people': 22359, 'movies': 9951, 'report_unchanged': True}, ensure_ascii=False))
