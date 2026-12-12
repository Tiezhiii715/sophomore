"""Prepare reuse of unambiguous Assignment 4 pairs; no PostgreSQL writes."""
import collections
import csv
import hashlib
import json
import sqlite3
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ass4 = root.parent / 'assignment4/data/tmdb_two_pass'
pairs = json.loads((ass4 / 'matches.json').read_text(encoding='utf-8'))
counts = collections.Counter(p['tmdb_id'] for p in pairs)
plots = {int(r['movieid']): r for r in csv.DictReader((ass4 / 'movie_plots.csv').open(encoding='utf-8', newline=''))}
db = sqlite3.connect('file:' + str(root.parent / 'assignment4/data/source_research/tmdb_crawl/audit.sqlite') + '?mode=ro', uri=True)
rows, excluded = [], []
for pair in pairs:
    if counts[pair['tmdb_id']] != 1:
        excluded.append(pair)
        continue
    plot = plots[pair['movieid']]
    assert plot['summary'].strip() and plot['source'].endswith('/' + str(pair['tmdb_id']))
    imdb = db.execute('SELECT imdb_id FROM movies WHERE id=?', (pair['tmdb_id'],)).fetchone()[0]
    rows.append({'movieid': pair['movieid'], 'tmdb_id': pair['tmdb_id'], 'imdb_id': imdb,
                 'baseline_title': pair['filmdb_title'], 'baseline_year': pair['filmdb_year'],
                 'summary': plot['summary'], 'source': plot['source']})
assert len(rows) == 8451 and len(excluded) == 18
preflight = json.loads((root / 'data/import_preflight.json').read_text(encoding='utf-8'))
payload = {'rows': rows, 'excluded_conflicting_pairs': excluded,
           'expected_movies_md5': preflight['expected_baseline']['movies_md5'],
           'matching_revision': '7f210d8db49c98b1f2bd722213875f0fa35514cd',
           'ass4_matches_sha256': hashlib.sha256((ass4 / 'matches.json').read_bytes()).hexdigest(),
           'ass4_plots_sha256': hashlib.sha256((ass4 / 'movie_plots.csv').read_bytes()).hexdigest()}
path = root / 'data/ass4_reuse_payload.json'
path.write_text(json.dumps(payload, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
(root / 'data/ass4_external_id_conflicts.json').write_text(json.dumps(excluded, ensure_ascii=False, indent=2), encoding='utf-8')
sql = (root / 'sql/adjustment_template.sql').read_text(encoding='utf-8')
digest = hashlib.sha256(path.read_bytes()).hexdigest()
sql = sql.replace('__REUSE_PATH__', path.as_posix()).replace('__REUSE_SHA256__', digest)
(root / 'sql/06_adjust_and_reuse_ass4.sql').write_text(sql, encoding='utf-8')
print(json.dumps({'old_movies_eligible': len(rows), 'conflicting_pairs_excluded': len(excluded),
                  'sha256': digest}, ensure_ascii=False))
