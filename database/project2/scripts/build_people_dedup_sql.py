import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
p=ROOT/'data/people_dedup_payload_20261204.json'
data=json.loads(p.read_text(encoding='utf-8'))
assert len(data['mapping'])==195 and len(data['groups'])==190
sha=hashlib.sha256(p.read_bytes()).hexdigest()
sql=(ROOT/'sql/people_dedup_template.sql').read_text(encoding='utf-8')
sql=sql.replace('__PAYLOAD_PATH__',p.as_posix()).replace('__PAYLOAD_SHA256__',sha)
sql=sql.replace('__SNAPSHOT_PATH__',(ROOT/'data/people_before_dedup_20261204.csv').as_posix())
(ROOT/'sql/24_merge_duplicate_people.sql').write_text(sql,encoding='utf-8')
print(json.dumps({'delete_people':len(data['mapping']),'groups':len(data['groups']),'payload_sha256':sha}))
