COPY (
SELECT jsonb_build_object(
 'database',current_database(),'exported_at',clock_timestamp(),
 'people',(SELECT jsonb_agg(to_jsonb(p) ORDER BY peopleid) FROM public.people p),
 'credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY movieid,peopleid,credited_as) FROM public.credits c),
 'original_credit_evidence',(SELECT jsonb_agg(to_jsonb(c) ORDER BY movieid,peopleid,credited_as)
     FROM p2_before_enrich20261204.credits c WHERE peopleid<=16489 AND movieid<=9204),
 'external_people',(SELECT jsonb_agg(to_jsonb(e) ORDER BY source,external_id) FROM public.people_external_ids e),
 'external_movies',(SELECT jsonb_agg(to_jsonb(e) ORDER BY source,external_id) FROM public.movie_external_ids e),
 'aliases',(SELECT jsonb_agg(to_jsonb(a) ORDER BY peopleid,alias) FROM public.people_aliases a),
 'foreign_keys',(SELECT jsonb_agg(jsonb_build_object('table',conrelid::regclass::text,'name',conname,'definition',pg_get_constraintdef(oid)))
     FROM pg_constraint WHERE contype='f' AND confrelid='public.people'::regclass),
 'merge_people',(SELECT jsonb_agg(to_jsonb(m)) FROM public.merge_people m)
) AS snapshot
) TO 'E:/chatgpt/database/project2/data/people_before_dedup_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
