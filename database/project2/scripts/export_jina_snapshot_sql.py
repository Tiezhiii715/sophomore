"""Prepare a fresh, read-only source export for the Jina vector run."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
out = root / 'data/jina_vectors_20261205'
out.mkdir(exist_ok=True)
sql = (root / 'sql/27_export_similarity_trial.sql').read_text(encoding='utf-8')
sql = sql.replace('-- Read-only snapshot for the 80% synopsis / 17% genre / 3% director trial.',
                  '-- Read-only fresh snapshot; original vectors are fingerprinted and preserved.')
sql = sql.replace("'database',current_database(),'exported_at',clock_timestamp(),", """'database',current_database(),'exported_at',clock_timestamp(),
   'old_feature_rows',(SELECT count(*) FROM p2_similarity_trial20261204.features),
   'old_embedding_fingerprint',(SELECT md5(string_agg(movieid::text||':'||embedding::text,E'\\n' ORDER BY movieid)) FROM p2_similarity_trial20261204.features),
   'old_feature_fingerprint',(SELECT md5(string_agg(to_jsonb(f)::text,E'\\n' ORDER BY movieid)) FROM p2_similarity_trial20261204.features f),""")
sql = sql.replace('E:/chatgpt/database/project2/data/similarity_trial_snapshot_20261204.csv',
                  (out / 'source_snapshot.csv').as_posix())
(root / 'sql/34_export_jina_snapshot.sql').write_text(sql, encoding='utf-8')
print('Prepared sql/34_export_jina_snapshot.sql')
