"""Verify real SQL results and build a single side-by-side comparison report."""
import csv
import hashlib
import json
from pathlib import Path

import numpy as np
from sklearn.metrics import ndcg_score

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/model_comparison_100_20261205'


def load(name):
    return json.loads((OUT / name).read_text(encoding='utf-8'))


def save(name, value):
    (OUT / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def main():
    csv.field_size_limit(100_000_000)
    with (OUT / 'sql_export.csv').open(encoding='utf-8', newline='') as stream:
        sql = json.loads(next(csv.DictReader(stream))['payload'])
    summary = load('summary.json')
    results = load('local_results.json')
    original_pools = json.loads((ROOT / 'data/weight_search_100_20261205/pool.json').read_text(encoding='utf-8'))
    original_candidates = {(r['target']['movieid'], c['movieid']): c for r in original_pools for c in r['candidates']}
    local_top = load('local_top10_reference.json')
    local_scores = load('local_judged_scores.json')
    metadata = sql['metadata']
    assert metadata['database'] == 'project2' and metadata['queries'] == 100
    assert metadata['actual_postgresql_query'] and metadata['source_tables_unchanged'] and metadata['feature_table_unchanged']
    assert metadata['weights'] == summary['weights'] and not metadata['weights_retuned']
    assert len(sql['top10']) == len(local_top) == 2000
    assert len(sql['judged_scores']) == len(local_scores) == 1200
    key = lambda r: (r['model'], r['target_movieid'], r['rank_no'])
    actual = {key(r): r for r in sql['top10']}
    local = {key(r): r for r in local_top}
    assert actual.keys() == local.keys()
    score_fields = ['synopsis_similarity', 'genre_similarity', 'director_similarity', 'similarity']
    max_error = 0.0
    for k in actual:
        assert actual[k]['movieid'] == local[k]['movieid'], ('Ranking mismatch', k, actual[k], local[k])
        for field in score_fields:
            error = abs(actual[k][field] - local[k][field])
            max_error = max(max_error, error)
            assert error < 1e-6, (k, field, error)
    pairkey = lambda r: (r['model'], r['target_movieid'], r['movieid'])
    pairs = {pairkey(r): r for r in sql['judged_scores']}
    for row in local_scores:
        actual_row = pairs[pairkey(row)]
        for field in score_fields:
            error = abs(actual_row[field] - row[field])
            max_error = max(max_error, error)
            assert error < 1e-6
    # Recalculate the ranking metric from SQL scores, not just from the local arrays.
    for item in results:
        target = item['target']['movieid']
        labels = item['judgments']
        for model in ['minilm', 'jina']:
            ranked = sorted(labels, key=lambda r: (-pairs[(model, target, r['movieid'])]['similarity'],
                -pairs[(model, target, r['movieid'])]['synopsis_similarity'], r['movieid']))
            assert [r['movieid'] for r in ranked] == item['models'][model]['judged_rank']
            gain = np.array([2 ** r['grade'] - 1 for r in ranked])
            metric = float(ndcg_score(gain[None, :], np.arange(6, 0, -1)[None, :], k=5, ignore_ties=True))
            assert abs(metric - item['models'][model]['ndcg_at_5']) < 1e-12
            for row in item['models'][model]['top10']:
                stored = actual[(model, target, row['rank'])]
                for field in score_fields:
                    row[field] = stored[field]
        for judgment in item['judgments']:
            candidate = original_candidates[(target, judgment['movieid'])]
            judgment['title'] = candidate['title']
            judgment['year'] = candidate['year']
            for model in ['minilm', 'jina']:
                judgment[model + '_rank'] = item['models'][model]['judged_rank'].index(judgment['movieid']) + 1
    for relative, expected in summary['preserved_sha256'].items():
        assert hashlib.sha256((ROOT / relative).read_bytes()).hexdigest() == expected, relative
    verification = {'sql_top10_rows_verified': 2000, 'sql_judged_pair_scores_verified': 1200,
        'rankings_match_independent_numpy': True, 'max_score_error': max_error,
        'sql_ndcg_matches_numpy': True, 'original_100_queries_and_600_labels_preserved': True,
        'weights_retuned': False, 'report_and_original_vector_files_unchanged': True,
        'database_metadata': metadata}
    summary['database_verified'] = True
    summary['sql_numpy_max_score_error'] = max_error
    save('verification.json', verification)
    save('summary.json', summary)
    save('results.json', results)
    save('sql_results.json', sql)
    template = (ROOT / 'scripts/model_comparison_100_template.html').read_text(encoding='utf-8')
    payload = json.dumps({'summary': summary, 'results': results}, ensure_ascii=False, separators=(',', ':')).replace('<', '\\u003c')
    report = template.replace('__COMPARISON_JSON__', payload)
    assert '__COMPARISON_JSON__' not in report
    (ROOT / 'data/MiniLM_Jina_100部并排对照_20261205.html').write_text(report, encoding='utf-8')
    a, b = summary['models']['minilm'], summary['models']['jina']
    lines = ['原100部电影：MiniLM与Jina并排对照（2026-12-05）', '',
        '两边固定：简介73%、题材18%、导演9%；相同9951部目录，每个查询排除自己后检索9950部。',
        '沿用原100个查询、原600条参考评分；没有重新调比例、改评分或重新生成向量。',
        '已实际执行PostgreSQL全库查询；100×2×10=2000条结果；1200组分项评分与NumPy独立复算一致。', '',
        '指标（只在每部电影原有6个参考候选中计算） | MiniLM | Jina',
        f"NDCG@5：{a['ndcg_at_5']:.6f} | {b['ndcg_at_5']:.6f}",
        f"参考候选前三名较相关占比：{a['precision_at_3_judged']:.2%} | {b['precision_at_3_judged']:.2%}",
        f"不同等级候选的顺序一致率：{a['pairwise_accuracy']:.2%} | {b['pairwise_accuracy']:.2%}",
        f"NDCG提高{summary['improved']}部、不变{summary['same']}部、下降{summary['worsened']}部。",
        f"全库前十名平均重合{summary['mean_top10_overlap']:.2f}部；第一名相同{summary['top1_same_count']}部。", '',
        '解释：Jina在旧参考评分上的平均排序更好，但有30部下降，提升并不均匀。',
        '边界：这些电影曾用于调比例，且参考分由助手给出；这是旧样本复测，不是独立新测试。',
        'NDCG得分只评价原6个候选内部顺序，不等于全库前十的推荐准确率。',
        '两模型的原始相似度分值尺度不同，不能直接用总分高低判断哪个模型更好。',
        '下表并排展示实际全库前十；未评分的新候选仍需检查内容。', '']
    for item in results:
        t = item['target']
        lines += [f"【{item['query_no']:03d}】{t['title']} ({t['year']})，编号{t['movieid']}",
            f"原6候选NDCG@5：MiniLM {item['models']['minilm']['ndcg_at_5']:.4f} | Jina {item['models']['jina']['ndcg_at_5']:.4f} | 变化 {item['ndcg_delta']:+.4f}",
            '排名 | MiniLM电影（年份；编号） | Jina电影（年份；编号）']
        for left, right in zip(item['models']['minilm']['top10'], item['models']['jina']['top10']):
            lines.append(f"{left['rank']:2d} | {left['title']} ({left['year']}; {left['movieid']}) | {right['title']} ({right['year']}; {right['movieid']})")
        lines.append('')
    (ROOT / 'data/MiniLM_Jina_100部并排对照_20261205.txt').write_text('\n'.join(lines) + '\n', encoding='utf-8')
    notes_path = ROOT / 'data/pending_report_notes.json'
    notes = json.loads(notes_path.read_text(encoding='utf-8'))
    notes['task2_model_comparison_100'] = {'queries': 100, 'fixed_labeled_pairs': 600,
        'models': summary['models'], 'weights': summary['weights'], 'weights_retuned': False,
        'improved': summary['improved'], 'same': summary['same'], 'worsened': summary['worsened'],
        'evaluation_scope': summary['evaluation_scope'], 'limitations': summary['limitations'],
        'verification': 'data/model_comparison_100_20261205/verification.json',
        'side_by_side': 'data/MiniLM_Jina_100部并排对照_20261205.html',
        'readable_text': 'data/MiniLM_Jina_100部并排对照_20261205.txt',
        'assessment': 'Jina improves average ranking on the frozen six-candidate pools; not proof of full-catalog recommendation accuracy.'}
    notes_path.write_text(json.dumps(notes, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'completed': True, 'database_verified': True, 'max_score_error': max_error,
        'models': summary['models'], 'improved': summary['improved'], 'same': summary['same'],
        'worsened': summary['worsened']}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
