import csv,json,sqlite3
from pathlib import Path
csv.field_size_limit(100_000_000)
d=Path(__file__).resolve().parents[1]/'data'
with (d/'people_before_enrichment_20261204.csv').open(encoding='utf-8',newline='') as f:
    live=json.loads(next(csv.DictReader(f))['snapshot'])
profiles={int(k):v for k,v in json.loads((d/'source_people_enrichment_profiles.json').read_text(encoding='utf-8')).items()}
external={x['peopleid']:int(x['external_id']) for x in live['external_people'] if x['source']=='tmdb'}
for pid in [16588,17415,18263,18517]:
    source=profiles.get(external.get(pid),{})
    print('Current identity',pid,external.get(pid),{k:source.get(k) for k in ['name','born','imdb_id']})
c=sqlite3.connect('file:'+str((d.parents[1]/'assignment4/data/source_research/tmdb_crawl/audit.sqlite').resolve())+'?mode=ro',uri=True)
for name in ['%Ruia%','%Randeria%','Pitof','Ira Wohl']:
    print('Source name lookup',name,c.execute('SELECT id,name FROM people WHERE name LIKE ?',(name,)).fetchall())
