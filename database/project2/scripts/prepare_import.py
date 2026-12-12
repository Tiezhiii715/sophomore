"""Prepare the authorized Project 2 import; this script never connects to a database."""
import collections
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKSPACE = ROOT.parent
sys.path.insert(0, str(WORKSPACE / 'assignment4/scripts'))
from validate_third_dataset import parse_snapshot, normalized_name

source = WORKSPACE / 'assignment4/data/source_research/tmdb_crawl'
movies = json.loads((source / 'project2_movies_1500.json').read_text(encoding='utf-8'))
reuse = json.loads((ROOT / 'data/person_reuse_evidence.json').read_text(encoding='utf-8'))['mapping']
baseline, aliases = parse_snapshot()
old_names = {normalized_name(n) for names in aliases.values() for n in names}
assert len(movies) == len({m['id'] for m in movies}) == 1500
assert not any(normalized_name(m[k]) in old_names for m in movies for k in ['title', 'original_title'])
assert len({m['imdb_id'] for m in movies if m.get('imdb_id')}) == sum(bool(m.get('imdb_id')) for m in movies)
for m in movies:
    assert all(m.get(k) for k in ['title', 'year', 'countries', 'genres', 'overview', 'directors', 'actors'])
    assert len(m['overview'].strip()) >= 80
    assert 2020 <= m['year'] <= 2026
    assert m['release_date'] <= '2026-12-03'
    assert all(p['name'].strip() and p['id'] for k in ['directors', 'actors'] for p in m[k])

people = {p['id']: dict(p, existing_peopleid=reuse.get(str(p['id'])))
          for m in movies for role in ['directors', 'actors'] for p in m[role]}
raw = Path('C:/Users/HUAWEI/Desktop/filmdb(1).sql')
lines = raw.read_text(encoding='utf-8-sig').splitlines()
old_people = []
old_credits = []
for line in lines:
    if line.startswith('INSERT INTO people VALUES'):
        parts = re.fullmatch(r"INSERT INTO people VALUES\((\d+),(NULL|'(?:''|[^'])*'),'((?:''|[^'])*)',(-?\d+),(NULL|-?\d+),'([^']*)'\);", line).groups()
        pid, first, last, born, died, gender = parts
        old_people.append([int(pid), '~' if first == 'NULL' else first[1:-1].replace("''", "'"), last.replace("''", "'"), born, '~' if died == 'NULL' else died, gender])
    elif line.startswith('INSERT INTO credits VALUES'):
        mid, pid, role = re.fullmatch(r"INSERT INTO credits VALUES\((\d+),(\d+),'([^']+)'\);", line).groups()
        old_credits.append([int(mid), int(pid), role])

def digest_rows(rows):
    return hashlib.md5('\n'.join('|'.join(map(str, row)) for row in sorted(rows)).encode('utf-8')).hexdigest()

expected = {
    'movies_md5': digest_rows([[mid, m['title'], m['country'], m['year'], '~' if m['runtime'] is None else m['runtime']] for mid, m in baseline.items()]),
    'people_md5': digest_rows(old_people),
    'credits_md5': digest_rows(old_credits),
    'max_movieid': max(baseline),
    'max_peopleid': max(p[0] for p in old_people),
}
payload = {'source': 'tmkhoa/tmdb-craw-dataset', 'revision': '7f210d8db49c98b1f2bd722213875f0fa35514cd',
           'reviewed_on': '2026-12-03', 'expected_baseline': expected,
           'movies': movies, 'people': list(people.values())}
payload_path = ROOT / 'data/import_payload.json'
payload_path.write_text(json.dumps(payload, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
payload_sha = hashlib.sha256(payload_path.read_bytes()).hexdigest()
template = (ROOT / 'sql/import_template.sql').read_text(encoding='utf-8')
script = template.replace('__PAYLOAD_PATH__', payload_path.as_posix()).replace('__PAYLOAD_SHA256__', payload_sha)
(ROOT / 'sql/03_import_tmdb_1500.sql').write_text(script, encoding='utf-8')
(ROOT / 'data/import_preflight.json').write_text(json.dumps({
    'source_revision': payload['revision'], 'payload_sha256': payload_sha,
    'movies': len(movies), 'source_people': len(people),
    'reused_people': sum(p['existing_peopleid'] is not None for p in people.values()),
    'new_people': sum(p['existing_peopleid'] is None for p in people.values()),
    'required_fields_complete': True, 'normalized_title_overlap_with_baseline': 0,
    'expected_baseline': expected,
    'years': dict(sorted(collections.Counter(m['year'] for m in movies).items())),
    'selection_limit': '2020-2026 candidate list accepted for import; no older movies added by this batch.',
    'person_reuse_limit': 'Name/alias and shared film/role evidence with one-to-one matches; unresolved identities remain separate.',
}, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({'movies': len(movies), 'people': len(people), 'payload_bytes': payload_path.stat().st_size,
                  'payload_sha256': payload_sha}, ensure_ascii=False))
