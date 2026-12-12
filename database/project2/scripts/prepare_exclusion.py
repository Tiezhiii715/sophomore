"""Prepare the user-authorized exclusion of the exact reviewed 753 original rows."""
import hashlib
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
inventory = json.loads((ROOT / 'data/unresolved_753_status_list.json').read_text(encoding='utf-8'))
rows = inventory['movies']
assert len(rows) == len({r['movieid'] for r in rows}) == 753
assert dict(Counter(r['current_status'] for r in rows)) == inventory['counts']
assert all(1 <= r['movieid'] <= 9204 for r in rows)
payload = {
    'authorization': '2026-12-03: User explicitly requested excluding and deleting these 753 original movies from Project 2 for overall data quality.',
    'scope': 'project2.public only; preserve filmdb / Assignment 4 and original SQL; retain recoverable pre-deletion snapshot.',
    'classification_note': 'These are matching/reuse outcomes, not 753 proven erroneous movies. The 18 conflicting mappings include both original duplicate records and Assignment 4 matching errors.',
    'counts': inventory['counts'],
    'movies': [{k: r[k] for k in ('movieid', 'title', 'year_released', 'country', 'runtime', 'current_status')} for r in rows],
}
path = ROOT / 'data/exclusion_753_payload.json'
path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
sha = hashlib.sha256(path.read_bytes()).hexdigest()
template = (ROOT / 'sql/exclusion_template.sql').read_text(encoding='utf-8')
sql = template.replace('__PAYLOAD_PATH__', path.as_posix()).replace('__PAYLOAD_SHA256__', sha)
(ROOT / 'sql/10_exclude_unresolved_753.sql').write_text(sql, encoding='utf-8')
print(json.dumps({'target_count': len(rows), 'counts': inventory['counts'], 'payload_sha256': sha}, ensure_ascii=False))
