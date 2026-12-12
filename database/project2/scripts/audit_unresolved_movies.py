"""Audit all currently unresolved original films against the imported batch.

Read-only for PostgreSQL and the source SQLite file. Potential overlaps are
review candidates, never automatic duplicate or nonduplicate verdicts.
"""
import collections
import json
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parent / 'assignment4/scripts'))
from validate_third_dataset import parse_snapshot, normalized_name


def main():
    baseline, aliases = parse_snapshot()
    copied = json.loads((ROOT / 'data/ass4_reuse_payload.json').read_text(encoding='utf-8'))
    resolved_ids = {r['movieid'] for r in copied['rows']}
    originals = {i: m for i, m in baseline.items() if i not in resolved_ids}
    imported = json.loads((ROOT / 'data/import_payload.json').read_text(encoding='utf-8'))['movies']
    source_path = ROOT.parent / 'assignment4/data/source_research/tmdb_crawl/audit.sqlite'
    db = sqlite3.connect('file:' + str(source_path) + '?mode=ro', uri=True)
    roles, wanted = {}, set()
    for movie in imported:
        row = db.execute('SELECT directors,actors FROM movies WHERE id=?', (movie['id'],)).fetchone()
        assert row is not None
        roles[movie['id']] = [set(json.loads(value)) for value in row]
        wanted.update(roles[movie['id']][0] | roles[movie['id']][1])
    names = {}
    wanted = sorted(wanted)
    for start in range(0, len(wanted), 500):
        batch = wanted[start:start+500]
        sql = 'SELECT id,name,aliases FROM people WHERE id IN (' + ','.join('?' * len(batch)) + ')'
        for pid, name, other_names in db.execute(sql, batch):
            names[pid] = {normalized_name(n) for n in [name] + json.loads(other_names) if n}
    source_data = {}
    for movie in imported:
        directors, actors = roles[movie['id']]
        source_data[movie['id']] = {
            'directors': set().union(*(names.get(pid, set()) for pid in directors)) if directors else set(),
            'actors': {pid: names.get(pid, set()) for pid in actors},
            'titles': {normalized_name(movie[k]) for k in ['title', 'original_title']},
            'countries': {c['iso_3166_1'].lower() for c in movie['countries']},
        }
    flagged, inventory, per_original = [], [], []
    same_year = near_year = 0
    for mid, old in originals.items():
        old_titles = {normalized_name(n) for n in aliases[mid]}
        old_directors = {normalized_name(n) for n in old['directors']}
        old_actors = {normalized_name(n) for n in old['actors']}
        country = {'sp': 'es'}.get(old['country'], old['country'])
        hits = 0
        for movie in imported:
            src = source_data[movie['id']]
            year_delta = abs(old['year']-movie['year'])
            same_year += year_delta == 0
            near_year += year_delta <= 2
            title = bool(old_titles & src['titles'])
            director = bool(old_directors & src['directors'])
            actors = [pid for pid, ns in src['actors'].items() if ns & old_actors]
            runtime = abs(old['runtime']-movie['runtime']) if old['runtime'] and movie['runtime'] else None
            country_agrees = country in src['countries']
            reasons = []
            if title:
                reasons.append('title_or_original_alias_matches_in_any_year')
            if year_delta <= 2 and (director or actors):
                reasons.append('year_within_2_and_director_or_cast_overlap')
            if runtime is not None and runtime <= 10:
                if director and country_agrees:
                    reasons.append('same_director_country_and_runtime_within_10_in_any_year')
                if country_agrees and len(actors) >= 2:
                    reasons.append('country_2_cast_and_runtime_within_10_in_any_year')
            if reasons:
                hits += 1
                flagged.append({
                    'old_movieid': mid, 'old_title': old['title'], 'old_year': old['year'],
                    'old_runtime': old['runtime'], 'tmdb_id': movie['id'],
                    'new_title': movie['title'], 'new_original_title': movie['original_title'],
                    'new_year': movie['year'], 'new_runtime': movie['runtime'],
                    'title_agrees': title, 'director_agrees': director,
                    'possible_shared_source_actors': actors,
                    'shared_actor_names': [db.execute('SELECT name FROM people WHERE id=?', (pid,)).fetchone()[0] for pid in actors],
                    'runtime_difference': runtime, 'country_agrees': country_agrees,
                    'screen_reasons': reasons, 'status': 'needs_review',
                })
        missing = [key for key in ['directors', 'actors', 'runtime'] if not old[key]]
        entry = {'movieid': mid, 'title': old['title'], 'year': old['year'],
                 'candidate_pairs_flagged': hits, 'missing_fields': missing}
        per_original.append(entry)
        if missing:
            inventory.append(entry)
    result = {
        'checked_on': '2026-12-03', 'database_changes': 'None',
        'originals_checked': len(originals), 'new_movies_checked': len(imported),
        'pairs_checked': len(originals)*len(imported), 'same_year_pairs': same_year,
        'pairs_within_two_years': near_year, 'full_source_cast_used': True,
        'actor_name_policy': 'Any normalized source name/alias overlap flags a possible identity; ambiguous names are not silently rejected.',
        'candidates': flagged, 'per_original': per_original,
        'missing_field_inventory': inventory,
        'limits': 'No flag means no duplicate candidate found under these rules, not proof of identity difference. Original years, alternate titles and credits may be incomplete or wrong.',
    }
    out = ROOT / 'data/unresolved_753_audit.json'
    out.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps({'originals_checked': len(originals), 'pairs_checked': result['pairs_checked'],
                      'flagged_pairs': len(flagged), 'originals_with_flags': len({r['old_movieid'] for r in flagged}),
                      'missing_director_and_cast': sum(not m['directors'] and not m['actors'] for m in originals.values())}, ensure_ascii=False))
    for row in flagged:
        print(json.dumps(row, ensure_ascii=False))


if __name__ == '__main__':
    main()
