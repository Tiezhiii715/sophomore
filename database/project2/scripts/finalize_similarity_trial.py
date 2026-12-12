"""Save actual SQL results separately from the held course report."""
import csv
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/similarity_trial_20261204'
with (OUT / 'sql_verification.csv').open(encoding='utf-8', newline='') as f:
    verification = json.loads(next(csv.DictReader(f))['verification'])
assert verification['movies_with_vectors'] == 9951
assert verification['ranked_rows'] == 60 and verification['queries'] == 6
assert verification['sql_numpy_rankings_match'] and verification['public_tables_unchanged']
assert verification['max_sql_numpy_score_error'] < 1e-6
with (OUT / 'sql_results.csv').open(encoding='utf-8', newline='') as f:
    results = list(csv.DictReader(f))
integer_fields = ['target_movieid', 'rank_no', 'movieid', 'year_released', 'synopsis_rank']
float_fields = ['synopsis_similarity', 'genre_similarity', 'director_similarity', 'similarity']
for row in results:
    for key in integer_fields:
        row[key] = int(row[key])
    for key in float_fields:
        row[key] = float(row[key])
    assert abs(row['similarity']-(.8*row['synopsis_similarity']+.17*row['genre_similarity']+.03*row['director_similarity'])) < 1e-12
assert len(results) == 60
manifest = json.loads((OUT / 'manifest.json').read_text(encoding='utf-8'))
target_names = {969: '星际穿越 / Interstellar', 1037: '盗梦空间 / Inception',
    10191: '流浪地球2', 10414: '哪吒之魔童闹海', 7514: '寻梦环游记 / Coco', 10642: '热辣滚烫'}
for target in target_names:
    rows = [r for r in results if r['target_movieid'] == target]
    assert len(rows) == 10 and len({r['movieid'] for r in rows}) == 10
    assert all(r['movieid'] != target for r in rows)
    assert sorted(r['rank_no'] for r in rows) == list(range(1, 11))
    assert all(rows[i]['similarity'] >= rows[i+1]['similarity'] for i in range(9))
(OUT / 'verification.json').write_text(json.dumps(verification, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
(OUT / 'results.json').write_text(json.dumps(results, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
lines = ['内容相似度试算结果（2026-12-04）', '',
    '公式：总分 = 0.80×简介余弦相似度 + 0.17×题材余弦相似度 + 0.03×导演余弦相似度。',
    '简介：沿用Ass4的all-MiniLM-L6-v2，同一固定版本，384维，L2归一化。',
    '题材：19维0/1指示向量后归一化，本次未使用IDF权重。',
    '导演：共同导演数 / sqrt(两部电影导演人数的乘积)，等价于导演指示向量的余弦。',
    '三个单位向量分别乘sqrt(0.80)、sqrt(0.17)、sqrt(0.03)再拼接，与本次分项加权计算等价。',
    '实际存储384维简介向量及题材、导演编号集合，避免存储大量导演维度的0。',
    '查询排除目标电影；总分降序，同分按简介分降序，再按movieid升序。',
    'SQL函数：p2_similarity_trial20261204.similar_movies(电影编号,返回条数)。',
    '覆盖9951部；6个目标各返回10部；SQL与独立NumPy计算的排名一致。',
    f"最大分数误差：{verification['max_sql_numpy_score_error']:.12g}。",
    '原有21张public表数据指纹在试算前后全部一致；向量和函数保存在独立试算schema。',
    f"模型256 token长度限制：{manifest['truncated_synopses']}条简介发生截断，与Ass4默认方式一致。", '',
    '初步观察：哪吒与热辣滚烫案例有主题接近的结果；Coco案例首位为The Mask of Zorro，内容匹配不理想。',
    'Inception案例中，共同题材让简介排名36、44、77的电影进入综合前三，题材分对排序的作用明显。',
    '这些是结果观察，尚未进行人工相关性标注，不能据此声称推荐准确率或权重最优。',
    '各目标与纯简介前十的重合数量只表示排序变化，不表示推荐准确率。',
    '本文件记录本次实际试算；主报告按约定暂不修改。', '']
for target, name in target_names.items():
    meta = next(t for t in manifest['targets'] if t['movieid'] == target)
    lines += [f"【{name}，movieid={target}】",
        f"与纯简介前十重合：{meta['top10_overlap_with_synopsis_only']}/10",
        '排名 | 电影（年份；编号） | 总分 | 简介 | 题材 | 导演 | 纯简介排名']
    for r in sorted((r for r in results if r['target_movieid'] == target), key=lambda r: r['rank_no']):
        lines.append(f"{r['rank_no']:2d} | {r['title']}（{r['year_released']}；{r['movieid']}） | "
            f"{r['similarity']:.4f} | {r['synopsis_similarity']:.4f} | {r['genre_similarity']:.4f} | "
            f"{r['director_similarity']:.4f} | {r['synopsis_rank']}")
    lines.append('')
(ROOT / 'data/相似度试算结果_20261204.txt').write_text('\n'.join(lines)+'\n', encoding='utf-8')
notes_path = ROOT / 'data/pending_report_notes.json'
notes = json.loads(notes_path.read_text(encoding='utf-8'))
notes['task2_decisions']['implementation_status'] = 'Trial executed in isolated schema for all 9951 films, six SQL-ranked top-10 examples.'
notes['task2_trial'] = {'executed': True, 'schema': 'p2_similarity_trial20261204',
    'evidence': 'data/similarity_trial_20261204/verification.json',
    'results': 'data/相似度试算结果_20261204.txt', 'model_manifest': 'data/similarity_trial_20261204/manifest.json',
    'sql': 'sql/28_run_similarity_trial.sql', 'observations': 'Mixed qualitative results; Coco poor and genre weighting strongly changes Inception ranking. No weight change applied.',
    'public_data_unchanged': True, 'feature_rows': 9951, 'sql_ranked_examples': 6}
notes_path.write_text(json.dumps(notes, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
assert hashlib.sha256((ROOT / 'report.md').read_bytes()).hexdigest() == 'c8d9b32b9c8dfa95a426507af0b96fc5f837488e7db3d288bef21978d3102c3b'
print(json.dumps({k:v for k,v in verification.items() if k != 'public_table_fingerprints'}, ensure_ascii=False, indent=2))
