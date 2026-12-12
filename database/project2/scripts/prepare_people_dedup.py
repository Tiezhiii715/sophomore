"""Resolve reviewed person identities; preserve homonyms and all relationship sets."""
import collections,csv,hashlib,json,sqlite3,unicodedata
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
DATA=ROOT/'data'
csv.field_size_limit(100_000_000)
def norm(value):
    return ''.join(c for c in unicodedata.normalize('NFKD',(value or '').casefold()) if c.isalnum())
def dump(name,obj):
    (DATA/name).write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
def main():
    snapshot_path=DATA/'people_before_dedup_20261204.csv'
    with snapshot_path.open(encoding='utf-8',newline='') as f:
        snapshot=json.loads(next(csv.DictReader(f))['snapshot'])
    assert snapshot['database']=='project2'
    people={r['peopleid']:r for r in snapshot['people']}
    assert len(people)==22554
    profiles={int(k):v for k,v in json.loads((DATA/'source_people_enrichment_profiles.json').read_text(encoding='utf-8')).items()}
    manual=json.loads((DATA/'people_dedup_manual_review_20261204.json').read_text(encoding='utf-8'))
    distinct_pairs={frozenset(r['peopleids']) for r in manual['confirmed_distinct']}
    tmdb={int(r['external_id']):r['peopleid'] for r in snapshot['external_people'] if r['source']=='tmdb'}
    person_tmdb={pid:sid for sid,pid in tmdb.items()}
    person_imdb={r['peopleid']:r['external_id'] for r in snapshot['external_people'] if r['source']=='imdb'}
    aliases=collections.defaultdict(set)
    for r in snapshot['aliases']: aliases[r['peopleid']].add(r['alias'])
    by_name=collections.defaultdict(set)
    for pid,p in people.items():
        for name in {p['display_name']}|aliases[pid]:
            if norm(name): by_name[norm(name)].add(pid)
    source_names={sid:{norm(n) for n in [profiles[sid]['name']]+profiles[sid]['aliases'] if n}
                  for sid in tmdb if sid in profiles}
    old_credit=collections.defaultdict(set)
    for r in snapshot['original_credit_evidence']:
        old_credit[r['movieid'],r['credited_as']].add(r['peopleid'])
    movie_map={r['movieid']:int(r['external_id']) for r in snapshot['external_movies'] if r['source']=='tmdb' and r['movieid']<=9204}
    db=sqlite3.connect('file:'+str((ROOT.parent/'assignment4/data/source_research/tmdb_crawl/audit.sqlite').resolve())+'?mode=ro',uri=True)
    support=collections.defaultdict(lambda:collections.defaultdict(list))
    for mid,tid in movie_map.items():
        row=db.execute('SELECT directors,actors FROM movies WHERE id=?',(tid,)).fetchone()
        assert row
        for raw,role in zip(row,['D','A']):
            for sid in json.loads(raw):
                if sid not in source_names: continue
                matched=set().union(*(by_name.get(n,set()) for n in source_names[sid]))
                for pid in matched&old_credit[mid,role]: support[sid][pid].append([mid,role])
    approved=[]; deferred=[]; distinct=[]
    for sid,anchor in tmdb.items():
        if sid not in profiles: continue
        p=profiles[sid]
        candidates=set().union(*(by_name.get(n,set()) for n in source_names[sid]))-{anchor}
        for pid in sorted(candidates):
            q=people[pid]; works=support[sid].get(pid,[])
            candidate_sid=person_tmdb.get(pid)
            candidate_profile=profiles.get(candidate_sid,{})
            imdb1=p.get('imdb_id') or person_imdb.get(anchor)
            imdb2=person_imdb.get(pid) or candidate_profile.get('imdb_id')
            row={'source_tmdb_id':sid,'anchor_peopleid':anchor,'candidate_peopleid':pid,
                 'source_name':p['name'],'candidate_name':q['display_name'],
                 'source_born':p['born'],'candidate_born':q['born'],
                 'source_imdb':imdb1,'candidate_imdb':imdb2,
                 'shared_original_film_roles':works}
            if frozenset([anchor,pid]) in distinct_pairs:
                distinct.append(dict(row,reason='manually_verified_distinct_people')); continue
            if imdb1 and imdb2:
                if imdb1==imdb2:
                    approved.append(dict(row,rule='same_external_imdb_identity',score=100)); continue
                distinct.append(dict(row,reason='different_external_imdb_identities')); continue
            if candidate_sid is not None:
                # A second source identity needs direct identity evidence, not just a shared name.
                deferred.append(dict(row,reason='different_tmdb_ids_without_shared_imdb_proof')); continue
            death_conflict=p['died'] is not None and q['died'] is not None and p['died']!=q['died']
            if death_conflict:
                distinct.append(dict(row,reason='conflicting_lifecycles')); continue
            birth_same=p['born'] is not None and p['born']==q['born']
            birth_conflict=p['born'] is not None and q['born'] is not None and p['born']!=q['born']
            gender_conflict=p['gender']!='?' and q['gender']!='?' and p['gender']!=q['gender']
            canonical_name=norm(p['name'])==norm(q['display_name'])
            rule=None; score=0
            if birth_same and (canonical_name or works or len(norm(q['display_name']))>=6) and (not gender_conflict or works):
                rule='name_or_official_alias_and_birth_year'; score=90+(3 if works else 0)
            elif works and not birth_conflict and not gender_conflict:
                rule='name_or_official_alias_and_original_film_role'; score=85
            elif canonical_name and len(works)>=2:
                rule='exact_name_and_multiple_original_film_roles_metadata_discrepancy'; score=84
            elif len(works)>=2 and not gender_conflict:
                rule='official_alias_and_multiple_original_film_roles_metadata_discrepancy'; score=84
            elif canonical_name and works and p['died'] is not None and p['died']==q['died']:
                rule='exact_name_original_film_role_and_same_death_year'; score=83
            elif canonical_name and works and not gender_conflict and birth_conflict and abs(p['born']-q['born'])<=3:
                rule='exact_name_original_film_role_minor_birth_year_discrepancy'; score=82
            if rule:
                approved.append(dict(row,rule=rule,score=score,
                    metadata_discrepancies={'birth':birth_conflict,'gender':gender_conflict}))
            else: deferred.append(dict(row,reason='name_match_insufficient_to_establish_identity'))
    for r in manual['confirmed_same_person']:
        assert tmdb[r['source_tmdb_id']]==r['anchor_peopleid']
        assert r['candidate_peopleid'] in people
        approved.append(dict(r,source_name=profiles[r['source_tmdb_id']]['name'],
            candidate_name=people[r['candidate_peopleid']]['display_name'],score=99,
            shared_original_film_roles=support[r['source_tmdb_id']].get(r['candidate_peopleid'],[])))
        deferred=[x for x in deferred if {x['anchor_peopleid'],x['candidate_peopleid']}!={r['anchor_peopleid'],r['candidate_peopleid']}]
    # Do not merge a target with competing unrelated external person identities.
    per_candidate=collections.defaultdict(set)
    for r in approved: per_candidate[r['candidate_peopleid']].add(r['anchor_peopleid'])
    conflicts={pid for pid,anchors in per_candidate.items() if len(anchors)>1}
    chosen=[]
    for r in approved:
        if r['candidate_peopleid'] in conflicts and r['rule']!='same_external_imdb_identity':
            deferred.append(dict(r,reason='competing_external_identity_anchors')); continue
        chosen.append(r)
    parent={pid:pid for pid in people}
    def find(pid):
        while parent[pid]!=pid:
            parent[pid]=parent[parent[pid]]; pid=parent[pid]
        return pid
    for r in chosen:
        a,b=find(r['anchor_peopleid']),find(r['candidate_peopleid'])
        if a!=b: parent[max(a,b)]=min(a,b)
    groups=collections.defaultdict(list)
    for pid in people: groups[find(pid)].append(pid)
    groups=[sorted(g) for g in groups.values() if len(g)>1]
    mapping=[]; source_conflicts=[]; groups_out=[]
    for group in sorted(groups):
        canonical=min(group) # Original FilmDB ids sort before every imported person id.
        overrides={r['keep_peopleid'] for r in manual['confirmed_same_person'] if r.get('keep_peopleid') in group}
        assert len(overrides)<=1
        if overrides: canonical=overrides.pop()
        by_source=collections.defaultdict(set)
        for r in snapshot['external_people']:
            if r['peopleid'] in group: by_source[r['source']].add(r['external_id'])
        multiple={s:sorted(ids) for s,ids in by_source.items() if len(ids)>1}
        if multiple:
            source_conflicts.append({'peopleids':group,'external_ids':multiple}); continue
        evidence=[r for r in chosen if r['anchor_peopleid'] in group and r['candidate_peopleid'] in group]
        groups_out.append({'keep_peopleid':canonical,'members':[people[i] for i in group],'evidence':evidence})
        for pid in group:
            if pid!=canonical: mapping.append({'drop_peopleid':pid,'keep_peopleid':canonical,
                'drop_name':people[pid]['display_name'],'keep_name':people[canonical]['display_name']})
    remap={r['drop_peopleid']:r['keep_peopleid'] for r in mapping}
    assert remap.get(16492)==7363
    assert all(target not in remap for target in remap.values())
    # All declared person dependencies are accounted for; the legacy helper is not a merge instruction.
    assert {r['table'].split('.')[-1] for r in snapshot['foreign_keys']}=={'credits','people_aliases','people_external_ids'}
    assert not any(r[k] in remap for r in snapshot['merge_people'] for k in ['id','should_be_id'])
    transformed_credits={(r['movieid'],remap.get(r['peopleid'],r['peopleid']),r['credited_as']) for r in snapshot['credits']}
    transformed_external={(r['source'],r['external_id'],remap.get(r['peopleid'],r['peopleid'])) for r in snapshot['external_people']}
    transformed_aliases={(remap.get(r['peopleid'],r['peopleid']),r['alias']) for r in snapshot['aliases']}
    for row in mapping: transformed_aliases.add((row['keep_peopleid'],row['drop_name']))
    metadata={'authorization':'2026-12-04 user explicitly requested deleting duplicate people.',
        'snapshot_sha256':hashlib.sha256(snapshot_path.read_bytes()).hexdigest(),
        'review_scope':'All current TMDB-mapped people against current names/aliases, using original FilmDB credit evidence (not credits added by enrichment).',
        'mapping':mapping,'groups':groups_out,'manual_review':manual,
        'expected_before':{'people':len(people),'credits':len(snapshot['credits']),'external_people':len(snapshot['external_people']),'aliases':len(snapshot['aliases'])},
        'expected_after':{'people':len(people)-len(mapping),'credits':len(transformed_credits),
            'external_people':len(transformed_external),'aliases':len(transformed_aliases)},
        'remaining_review':deferred,'distinct_identity_evidence':distinct,'source_conflict_groups':source_conflicts}
    dump('people_dedup_payload_20261204.json',metadata)
    summary={'merge_groups':len(groups_out),'people_to_delete':len(mapping),
        'introduced_people_to_delete':sum(r['drop_peopleid']>16489 for r in mapping),
        'original_duplicate_people_to_delete':sum(r['drop_peopleid']<=16489 for r in mapping),
        'expected_before':metadata['expected_before'],'expected_after':metadata['expected_after'],
        'deferred_pair_cases':len(deferred),'distinct_identity_pairs':len(distinct),'source_conflict_groups':source_conflicts}
    dump('people_dedup_preflight_20261204.json',summary)
    lines=['已核实人员去重名单：优先保留原库编号；全智贤保留原已映射且出生年相符的7162。先转移关系，再删除重复记录。','']
    for g in groups_out:
        lines.append(f"保留 {g['keep_peopleid']}；组内人员："+'；'.join(f"{p['peopleid']} {p['display_name']}（{p['born']}）" for p in g['members']))
        for e in g['evidence']:
            lines.append(f"  TMDB={e['source_tmdb_id']}，规则={e['rule']}，原库作品角色={e['shared_original_film_roles']}")
    (DATA/'已核实人员去重名单_20261204.txt').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    print(json.dumps(summary,ensure_ascii=False),flush=True)
if __name__=='__main__': main()
