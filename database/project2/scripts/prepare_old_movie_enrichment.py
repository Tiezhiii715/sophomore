"""Prepare old-film genre/cast enrichment, preserving identity evidence for review."""
import collections
import csv
import hashlib
import json
import re
import sqlite3
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT.parent
DATA = ROOT / 'data'
SOURCE = WORK / 'assignment4/data/source_research/tmdb_crawl'
sys.path.insert(0, str(WORK / 'tmp/movie_data_deps'))

def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFKD', (s or '').casefold()) if c.isalnum())

def dump(name, data):
    (DATA / name).write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')

def load_snapshot():
    csv.field_size_limit(100_000_000)
    with (DATA / 'people_before_enrichment_20261204.csv').open(encoding='utf-8', newline='') as f:
        return json.loads(next(csv.DictReader(f))['snapshot'])

def main():
    live = load_snapshot()
    web = json.loads((DATA/'old_movie_web_supplements.json').read_text(encoding='utf-8'))
    redirects = {r['from']:r['to'] for r in web['source_person_redirects']}
    additional_directors = {r['movieid']:r['source_peopleid'] for r in web['additional_directors']}
    additional_cast = collections.defaultdict(list)
    for r in web.get('additional_cast',[]): additional_cast[r['movieid']].append(r['source_peopleid'])
    assert live['database'] == 'project2'
    old_movies = {r['movieid']:r for r in json.loads((DATA/'ass4_reuse_payload.json').read_text(encoding='utf-8'))['rows']}
    movie_map = {r['movieid']:int(r['external_id']) for r in live['external_movies'] if r['source']=='tmdb'}
    assert len(old_movies)==8451 and all(movie_map[mid]==m['tmdb_id'] for mid,m in old_movies.items())
    db = sqlite3.connect('file:'+str((SOURCE/'audit.sqlite').resolve())+'?mode=ro', uri=True)
    db.row_factory = sqlite3.Row
    movies = []
    wanted = {int(r['external_id']) for r in live['external_people'] if r['source']=='tmdb'}
    for mid, old in old_movies.items():
        row = dict(db.execute('SELECT id,title,year,genres,directors,actors FROM movies WHERE id=?',(old['tmdb_id'],)).fetchone())
        genres, directors, actors = (json.loads(row[k]) for k in ['genres','directors','actors'])
        directors = [redirects.get(sid,sid) for sid in directors]
        if not directors and mid in additional_directors: directors=[additional_directors[mid]]
        if not actors and mid in additional_cast: actors=additional_cast[mid]
        movies.append({'movieid':mid,'tmdb_id':row['id'],'title':old['baseline_title'],
                       'genres':[g['name'] for g in genres], 'genre_source':'tmdb',
                       'directors':directors,'actors':actors[:5],'all_actor_ids_for_identity_evidence':actors})
        wanted.update(directors); wanted.update(actors[:5])
    profiles_path = DATA/'source_people_enrichment_profiles.json'
    if profiles_path.exists():
        profiles = {int(k):v for k,v in json.loads(profiles_path.read_text(encoding='utf-8')).items()}
    else:
        profiles = {}
        id_pattern = re.compile(rb'"person_id"\s*:\s*(\d+)')
        paths = sorted(SOURCE.glob('person_*.jsonl'), key=lambda p:('02_02_2026' in p.name,p.name))
        for path in paths:
            print('Reading identity details: '+path.name, flush=True)
            with path.open('rb') as f:
                for line in f:
                    match = id_pattern.search(line[:256])
                    if not match or int(match[1]) not in wanted:
                        continue
                    obj = json.loads(line); p = obj.get('person_detail') or {}; pid = obj.get('person_id')
                    if p.get('id')!=pid or not p.get('name'):
                        continue
                    profiles[pid] = {'id':pid,'name':p['name'],'aliases':p.get('also_known_as') or [],
                        'born':int(p['birthday'][:4]) if p.get('birthday') else None,
                        'died':int(p['deathday'][:4]) if p.get('deathday') else None,
                        'gender':{1:'F',2:'M'}.get(p.get('gender'),'?'),'imdb_id':p.get('imdb_id')}
        dump(profiles_path.name, profiles)
    # Attach cache aliases and preserve all resolved source identifiers.
    for pid in wanted:
        row = db.execute('SELECT name,aliases FROM people WHERE id=?',(pid,)).fetchone()
        if row is not None and pid not in profiles:
            profiles[pid] = {'id':pid,'name':row['name'],'aliases':json.loads(row['aliases']),
                'born':None,'died':None,'gender':'?','imdb_id':None}
        elif row is not None:
            profiles[pid]['aliases'] = sorted(set(profiles[pid]['aliases']+[row['name']]+json.loads(row['aliases'])))
    # Supplement missing genres by the exact same TMDB ID in local public datasets.
    import duckdb
    dd = duckdb.connect(); dd.execute("SET threads=2")
    fallback = []
    missing = [m['tmdb_id'] for m in movies if not m['genres']]
    dd.execute('CREATE TABLE wanted(id BIGINT PRIMARY KEY)')
    dd.executemany('INSERT INTO wanted VALUES (?)',[(i,) for i in missing])
    records = dd.execute('''SELECT tmdb_id,film_slug,genres,num_ratings FROM read_parquet(?)
        WHERE tmdb_id IN (SELECT id FROM wanted) AND len(genres)>0
        QUALIFY row_number() OVER (PARTITION BY tmdb_id ORDER BY num_ratings DESC NULLS LAST,film_slug)=1''',
        [str(ROOT/'data/source_checks/letterboxd/data/films.parquet')]).fetchall()
    genre_vocab = {g['genre_name'] for g in live['genres']}
    by_id = {m['tmdb_id']:m for m in movies}
    for tid, slug, labels, _ in records:
        labels = [g for g in labels if g in genre_vocab]
        if labels:
            by_id[tid]['genres'] = labels; by_id[tid]['genre_source']='letterboxd'
            fallback.append({'tmdb_id':tid,'source':'letterboxd','source_url':'https://letterboxd.com/film/'+slug+'/', 'genres':labels})
    missing = [m['tmdb_id'] for m in movies if not m['genres']]
    if missing:
        dd.execute('DELETE FROM wanted'); dd.executemany('INSERT INTO wanted VALUES (?)',[(i,) for i in missing])
        records = dd.execute('''SELECT id,genres,tconst FROM read_csv(?,header=true,all_varchar=true,max_line_size=10000000)
            WHERE try_cast(id AS BIGINT) IN (SELECT id FROM wanted)''',
            [str(WORK/'assignment4/data/source_research/tmdb_imdb/TMDB_IMDB.csv')]).fetchall()
        options = collections.defaultdict(set)
        for tid, raw, imdb in records:
            labels = {g.strip() for g in (raw or '').split(',')} & genre_vocab
            if labels: options[int(tid)].add(tuple(sorted(labels)))
        for tid, variants in options.items():
            if len(variants)==1:
                labels=list(next(iter(variants))); by_id[tid]['genres']=labels; by_id[tid]['genre_source']='tmdb_imdb'
                fallback.append({'tmdb_id':tid,'source':'tmdb_imdb','genres':labels})
    # Identify source people already credited on the same accepted movie in the same role.
    by_mid = {m['movieid']:m for m in movies}
    for row in web['genres']:
        assert not by_mid[row['movieid']]['genres']
        assert set(row['genres']) <= genre_vocab
        by_mid[row['movieid']]['genres']=row['genres']
        by_mid[row['movieid']]['genre_source']='web_review'
        fallback.append(dict(row,tmdb_id=by_mid[row['movieid']]['tmdb_id'],source='web_review'))
    people = {r['peopleid']:r for r in live['people']}
    by_name = collections.defaultdict(set)
    for pid,p in people.items():
        by_name[norm(p['display_name'])].add(pid)
        if p['surname']:
            by_name[norm(' '.join(v for v in [p['first_name'],p['surname']] if v))].add(pid)
    credits = collections.defaultdict(set)
    for r in live['credits']: credits[r['movieid'],r['credited_as']].add(r['peopleid'])
    support = collections.defaultdict(lambda:collections.defaultdict(list))
    for m in movies:
        for key,role in [('directors','D'),('all_actor_ids_for_identity_evidence','A')]:
            for sid in m[key]:
                p=profiles.get(sid)
                if not p: continue
                candidates=set().union(*(by_name.get(norm(n),set()) for n in [p['name']]+p['aliases'] if n))
                for pid in candidates & credits[m['movieid'],role]:
                    support[sid][pid].append([m['movieid'],role])
    existing = {int(r['external_id']):r['peopleid'] for r in live['external_people'] if r['source']=='tmdb'}
    occupied = {r['peopleid']:int(r['external_id']) for r in live['external_people'] if r['source']=='tmdb'}
    matches = {}; reasons = {}; possible_merges = []; unresolved = []; selected = set()
    missing_role_targets = {(m['movieid'],role) for m in movies for role in ['D','A'] if not credits[m['movieid'],role]}
    movie_wanted = {sid for m in movies for key,role in [('directors','D'),('actors','A')]
        if (m['movieid'],role) in missing_role_targets for sid in m[key]}
    distinct_identities = {
        18323:'Director born 1959 versus original actor born 1910.',
        61949:'Animation director born 1961 versus original actor who died in 1951.',
        71786:'Source director lifecycle 1892-1950 differs from original actor lifecycle 1895-1969; do not merge the original mixed credit context.',
        86293:'Robert M. Young (1924) versus Robert Young (1907), different canonical names and lifecycles.',
        120218:'Source IMDb nm0731253 differs from existing mapped John Roberts IMDb nm4064518.',
        128435:'Andrea Scotti IMDb nm0779981 differs from Andrew Scott IMDb nm0778831; alias alone is insufficient.',
        199201:'Director David Bradley (1920), IMDb nm0103192, differs from actor David Bradley (1942), IMDb nm0103195.',
        1863287:'Source Kim Sung-hoon IMDb nm6530002 differs from mapped Kim Seong-hun IMDb nm1826454.'}
    for sid in sorted(wanted):
        if sid not in existing and sid not in movie_wanted: continue
        p=profiles.get(sid)
        if not p:
            unresolved.append({'source_id':sid,'reason':'Source person details unavailable'}); continue
        names={norm(n) for n in [p['name']]+p['aliases'] if n}
        candidates=set().union(*(by_name.get(n,set()) for n in names))
        strong=[]
        for pid in candidates:
            q=people[pid]
            birth_agrees=p['born'] is not None and p['born']==q['born']
            film_evidence=support[sid].get(pid,[])
            birth_conflict=p['born'] is not None and q['born'] is not None and p['born']!=q['born']
            gender_conflict=p['gender']!='?' and q['gender']!='?' and p['gender']!=q['gender']
            death_conflict=p['died'] is not None and q['died'] is not None and p['died']!=q['died']
            exact_name=norm(p['name'])==norm(q['display_name'])
            strong_context=birth_agrees or (exact_name and (len(film_evidence)>=2
                or (film_evidence and not death_conflict and not gender_conflict and p['born'] is not None
                    and q['born'] is not None and abs(p['born']-q['born'])<=3)
                or (film_evidence and not death_conflict)))
            if ((birth_agrees or film_evidence) and not birth_conflict and not gender_conflict) or strong_context:
                strong.append({'peopleid':pid,'name':q['display_name'],'born':q['born'],
                    'birth_agrees':birth_agrees,'shared_movie_role_evidence':film_evidence,
                    'original_metadata_conflicts':{'birth':birth_conflict,'gender':gender_conflict,'death':death_conflict}})
        if sid in existing:
            matches[sid]=existing[sid]; reasons[sid]='existing_external_id'
            alternatives=[x for x in strong if x['peopleid']!=existing[sid]]
            if alternatives:
                possible_merges.append({'tmdb_id':sid,'source_name':p['name'],'source_born':p['born'],
                    'mapped_peopleid':existing[sid],'alternatives':alternatives})
            continue
        if sid in distinct_identities:
            matches[sid]=None; reasons[sid]={'new_distinct_person_review':distinct_identities[sid]}; continue
        available=[x for x in strong if x['peopleid'] not in occupied and x['peopleid'] not in selected]
        if len(available)==1:
            pid=available[0]['peopleid']; matches[sid]=pid; selected.add(pid)
            reasons[sid]=available[0]
        elif strong or candidates:
            unresolved.append({'source_id':sid,'name':p['name'],'reason':'Existing name candidates need identity review',
                'candidates':sorted(candidates),'strong_evidence':strong,
                'candidate_context':[{'peopleid':pid,'source_born':p['born'],'existing_born':people[pid]['born'],
                    'shared_movie_role_evidence':support[sid].get(pid,[])} for pid in candidates]})
        elif sid in movie_wanted:
            matches[sid]=None; reasons[sid]='new_source_person_no_existing_name_candidate'
    targets=[]
    for sid in sorted(movie_wanted):
        if sid not in matches: continue
        targets.append(dict(profiles[sid],existing_peopleid=matches[sid],matching_evidence=reasons[sid]))
    roles=[]; missing_roles=[]
    for m in movies:
        for key,role in [('directors','D'),('actors','A')]:
            if (m['movieid'],role) not in missing_role_targets: continue
            for sid in m[key]:
                if sid in matches: roles.append({'movieid':m['movieid'],'source_peopleid':sid,'credited_as':role})
                else: missing_roles.append({'movieid':m['movieid'],'source_peopleid':sid,'credited_as':role})
    payload={'source_revision':'7f210d8db49c98b1f2bd722213875f0fa35514cd',
        'snapshot_sha256':hashlib.sha256((DATA/'people_before_enrichment_20261204.csv').read_bytes()).hexdigest(),
        'movies':[{k:v for k,v in m.items() if k!='all_actor_ids_for_identity_evidence'} for m in movies],
        'people':targets,'credits':roles,'genre_fallback_evidence':fallback,
        'scope':'Genres for all retained originals; supplement directors/actors only where that role is entirely absent, keeping every existing credit.',
        'rule':'Existing external ID first; otherwise unique name/alias with birth year or shared movie/role. Exact names with repeated common work, matching birth year, or matching death and work can resolve original metadata conflicts, which remain logged. Reviewed distinct people stay separate. Ambiguous names are deferred.',
        'web_supplements':web,
        'deferred_people':unresolved,'deferred_credits':missing_roles,'existing_duplicate_candidates':possible_merges}
    dump('old_movie_enrichment_payload.json',payload)
    summary={'old_movies':len(movies),'with_genres':sum(bool(m['genres']) for m in movies),
        'source_genre_gaps_remaining':[{'movieid':m['movieid'],'tmdb_id':m['tmdb_id'],'title':m['title']} for m in movies if not m['genres']],
        'genre_fallback_movies':len(fallback),'people':len(targets),'create_people':sum(p['existing_peopleid'] is None for p in targets),
        'reuse_people':sum(p['existing_peopleid'] is not None for p in targets),'deferred_people':len(unresolved),
        'deferred_credits':len(missing_roles),'existing_duplicate_candidates':len(possible_merges),'credits':len(roles)}
    dump('old_movie_enrichment_preflight.json',summary)
    dump('person_identity_review_20261204.json',{'possible_existing_duplicates':possible_merges,'deferred_people':unresolved})
    print(json.dumps(summary,ensure_ascii=False),flush=True)

if __name__=='__main__': main()
