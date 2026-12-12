import json,re
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
data=ROOT/'data'
source=ROOT.parent/'assignment4/data/source_research/tmdb_crawl'
p=data/'source_people_enrichment_profiles.json'
profiles=json.loads(p.read_text(encoding='utf-8'))
extra=json.loads((data/'old_movie_web_supplements.json').read_text(encoding='utf-8'))
wanted=set(extra['person_profile_ids_to_extract'])
pat=re.compile(rb'"person_id"\s*:\s*(\d+)')
for path in sorted(source.glob('person_*.jsonl'),key=lambda p:('02_02_2026' in p.name,p.name)):
    with path.open('rb') as f:
        for line in f:
            m=pat.search(line[:256])
            if not m or int(m[1]) not in wanted: continue
            obj=json.loads(line); d=obj.get('person_detail') or {}; pid=obj.get('person_id')
            if d.get('id')!=pid or not d.get('name'): continue
            profiles[str(pid)]={'id':pid,'name':d['name'],'aliases':d.get('also_known_as') or [],
                'born':int(d['birthday'][:4]) if d.get('birthday') else None,
                'died':int(d['deathday'][:4]) if d.get('deathday') else None,
                'gender':{1:'F',2:'M'}.get(d.get('gender'),'?'),'imdb_id':d.get('imdb_id')}
p.write_text(json.dumps(profiles,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
print(json.dumps({i:profiles.get(str(i)) for i in wanted},ensure_ascii=False))
