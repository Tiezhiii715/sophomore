import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/similarity_trial_20261204'
manifest = json.loads((OUT / 'manifest.json').read_text(encoding='utf-8'))
assert manifest['movies'] == 9951 and manifest['weights'] == {'synopsis': .8, 'genres': .17, 'directors': .03}
paths = {
    'SNAPSHOT': ROOT / 'data/similarity_trial_snapshot_20261204.csv',
    'FEATURES': OUT / 'features.csv',
    'MANIFEST': OUT / 'manifest.json',
    'REFERENCE': OUT / 'numpy_reference.json',
}
assert hashlib.sha256(paths['SNAPSHOT'].read_bytes()).hexdigest() == manifest['snapshot_sha256']
assert hashlib.sha256(paths['FEATURES'].read_bytes()).hexdigest() == manifest['features_sha256']
sql = (ROOT / 'sql/similarity_trial_template.sql').read_text(encoding='utf-8')
for name, path in paths.items():
    sql = sql.replace(f'__{name}_PATH__', path.as_posix())
sql = sql.replace('__SNAPSHOT_SHA__', manifest['snapshot_sha256']).replace('__FEATURES_SHA__', manifest['features_sha256'])
assert '__' not in sql
(ROOT / 'sql/28_run_similarity_trial.sql').write_text(sql, encoding='utf-8')
print(json.dumps({'movies': manifest['movies'], 'targets': manifest['targets'], 'sql_ready': True}, ensure_ascii=False))
