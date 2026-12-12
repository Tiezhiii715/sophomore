"""Record the verified additive import without editing the held main report."""
import csv
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/jina_vectors_20261205'


def main():
    manifest_path = OUT / 'manifest.json'
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    with (OUT / 'sql_verification.csv').open(encoding='utf-8', newline='') as stream:
        verification = json.loads(next(csv.DictReader(stream))['verification'])
    assert verification['database'] == 'project2'
    assert verification['old_vector_count'] == verification['new_vector_count'] == 9951
    assert verification['old_dimensions'] == 384 and verification['new_dimensions'] == 768
    for key in ['stored_vectors_match_import', 'old_vectors_unchanged', 'old_features_unchanged', 'public_tables_unchanged', 'original_query_results_unchanged']:
        assert verification[key] is True
    assert verification['old_embedding_fingerprint'] == manifest['old_embedding_fingerprint']
    assert verification['features_sha256'] == manifest['features_sha256']
    assert verification['model_revision'] == manifest['revision']
    assert verification['new_max_squared_norm_error'] < 1e-5
    paths = {'old_vectors': ROOT / 'data/similarity_trial_20261204/synopsis_vectors.npy',
             'old_manifest': ROOT / 'data/similarity_trial_20261204/manifest.json', 'report': ROOT / 'report.md'}
    assert {key: hashlib.sha256(path.read_bytes()).hexdigest() for key, path in paths.items()} == manifest['preserved_file_sha256']
    (OUT / 'verification.json').write_text(json.dumps(verification, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    manifest['database_imported'] = True
    manifest['database_column'] = 'p2_similarity_trial20261204.features.embedding_jina'
    manifest['database_verified_at'] = verification['verified_at']
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    notes_path = ROOT / 'data/pending_report_notes.json'
    notes = json.loads(notes_path.read_text(encoding='utf-8'))
    notes['task2_jina_embeddings'] = {
        'model': manifest['model'], 'revision': manifest['revision'], 'movies': 9951,
        'dimensions': 768, 'column': manifest['database_column'], 'old_vectors_preserved': True,
        'prompt': manifest['prompt'], 'pooling': manifest['pooling'], 'normalization': manifest['normalization'],
        'truncated_synopses': 0, 'main_report_unchanged': True,
        'verification': 'data/jina_vectors_20261205/verification.json',
        'model_comparison_status': 'Not evaluated yet; no claim of improved movie retrieval.',
        'existing_similarity_function_and_weights_unchanged': True,
    }
    notes_path.write_text(json.dumps(notes, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    text = '\n'.join([
        '电影简介 Jina 向量转换记录（2026-12-05）', '',
        f"模型：{manifest['model']}", f"固定版本：{manifest['revision']}",
        '范围：当前 project2 数据库全部9951部电影。',
        '输入：现有简介原文，统一 Document: 前缀；last-token pooling；L2归一化。',
        '输出：768维float32向量；无简介截断；批量与单条编码一致性检查通过。',
        f"本批简介最长输入：{manifest['longest_input_tokens']} token。",
        f"本地运行耗时（含加载、校验与导出）：{manifest['elapsed_seconds']}秒。", '',
        '数据库位置：p2_similarity_trial20261204.features.embedding_jina，vector(768)。',
        '原向量位置：同表 embedding，vector(384)，全部保留。',
        '核验：新旧各9951条；旧向量及原特征指纹一致；21张public表数据指纹一致；新向量逐条与导入文件一致。',
        '原相似度查询函数、比例和主报告均未修改；新旧模型效果尚待对照检验。', '',
    ])
    (ROOT / 'data/Jina向量转换记录_20261205.txt').write_text(text, encoding='utf-8')
    print(json.dumps({k: v for k, v in verification.items() if k != 'public_table_fingerprints'}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
