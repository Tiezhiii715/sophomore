import csv,json,collections
from pathlib import Path
DATA=Path(__file__).resolve().parents[1]/'data'
csv.field_size_limit(100_000_000)
with (DATA/'people_before_dedup_20261204.csv').open(encoding='utf-8',newline='') as f: s=json.loads(next(csv.DictReader(f))['snapshot'])
ps={r['peopleid']:r for r in s['people']}
profiles={int(k):v for k,v in json.loads((DATA/'source_people_enrichment_profiles.json').read_text(encoding='utf-8')).items()}
movies={r['movieid']:(r['baseline_title'],r['baseline_year']) for r in json.loads((DATA/'ass4_reuse_payload.json').read_text(encoding='utf-8'))['rows']}
p=json.loads((DATA/'people_dedup_payload_20261204.json').read_text(encoding='utf-8'))
targets={'Miranda Tapsell','Timothy Simons','Henry Zaga','Adam Brooks','Chen Hao','Song Yang','Ning Chang','Sul Kyung-gu','Gianna Jun','Lu Yang'}
for r in p['remaining_review']:
    if r['source_name'] not in targets: continue
    ids=[r['anchor_peopleid'],r['candidate_peopleid']]
    print(json.dumps({'source':profiles.get(r['source_tmdb_id']), 'people':[ps[i] for i in ids],
        'original_films':[(x['peopleid'],x['movieid'],movies.get(x['movieid']),x['credited_as']) for x in s['original_credit_evidence'] if x['peopleid'] in ids]},ensure_ascii=False))
