SELECT 'people_before' AS item, verification#>>'{before,people}' AS result
FROM p2_before_people_dedup20261204.dedup_verification
UNION ALL SELECT 'people_now',count(*)::text FROM public.people
UNION ALL SELECT 'deleted_duplicates',verification->>'deleted_people' FROM p2_before_people_dedup20261204.dedup_verification
UNION ALL SELECT 'movies_unchanged',count(*)::text FROM public.movies
UNION ALL SELECT 'external_person_ids',count(*)::text FROM public.people_external_ids
UNION ALL SELECT 'relationships_preserved',verification->>'all_canonical_relationship_sets_preserved' FROM p2_before_people_dedup20261204.dedup_verification
UNION ALL SELECT 'deleted_ids_remaining',count(*)::text FROM public.people JOIN p2_before_people_dedup20261204.person_remap ON peopleid=drop_peopleid;
