COPY (
 SELECT jsonb_build_object(
    'exported_at',clock_timestamp(),'database',current_database(),
    'people',(SELECT jsonb_agg(to_jsonb(p) ORDER BY peopleid) FROM public.people p),
    'credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY movieid,peopleid,credited_as) FROM public.credits c),
    'external_people',(SELECT jsonb_agg(to_jsonb(e) ORDER BY source,external_id) FROM public.people_external_ids e),
    'external_movies',(SELECT jsonb_agg(to_jsonb(e) ORDER BY source,external_id) FROM public.movie_external_ids e),
    'genres',(SELECT jsonb_agg(to_jsonb(g) ORDER BY genreid) FROM public.genres g)
 ) AS snapshot
) TO 'E:/chatgpt/database/project2/data/people_before_enrichment_20261204.csv'
 WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
