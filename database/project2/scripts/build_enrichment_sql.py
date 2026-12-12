import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
p=ROOT/'data/old_movie_enrichment_payload.json'
data=json.loads(p.read_text(encoding='utf-8'))
assert len(data['movies'])==8451 and all(m['genres'] for m in data['movies'])
assert len(data['people'])==len({p['id'] for p in data['people']})
sha=hashlib.sha256(p.read_bytes()).hexdigest()
sql=(ROOT/'sql/enrich_old_movies_template.sql').read_text(encoding='utf-8')
sql=sql.replace('__PAYLOAD_PATH__',p.as_posix()).replace('__PAYLOAD_SHA256__',sha)
sql=sql.replace('__SNAPSHOT_PATH__',(ROOT/'data/people_before_enrichment_20261204.csv').as_posix())
(ROOT/'sql/18_enrich_old_movies.sql').write_text(sql,encoding='utf-8')
print(json.dumps({'payload_sha256':sha,'movies':len(data['movies']),'source_people':len(data['people']),'source_credits':len(data['credits'])}))
