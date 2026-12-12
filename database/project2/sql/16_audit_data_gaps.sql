COPY (
SELECT jsonb_build_object(
 'checked_at',clock_timestamp(),'database',current_database(),
 'runtime_distribution',(SELECT jsonb_agg(to_jsonb(q)) FROM (
    SELECT CASE WHEN movieid<=9204 THEN 'old' ELSE 'new' END AS batch,runtime,count(*) AS rows
    FROM public.movies WHERE runtime IS NULL OR runtime<=0 GROUP BY 1,runtime ORDER BY 1,runtime NULLS FIRST) q),
 'invalid_old_runtime_unchanged',(SELECT count(*) FROM public.movies m
    JOIN p2_original_20261203.movies b USING(movieid) WHERE m.runtime<=0 AND m.runtime IS NOT DISTINCT FROM b.runtime),
 'invalid_runtime_samples',(SELECT jsonb_agg(to_jsonb(q)) FROM (
    SELECT movieid,title,year_released,runtime FROM public.movies WHERE runtime<=0 ORDER BY movieid LIMIT 12) q),
 'old_missing_genres_with_tmdb',(SELECT count(*) FROM public.movies m
    JOIN public.movie_external_ids e USING(movieid) WHERE m.movieid<=9204 AND e.source='tmdb'
    AND NOT EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid)),
 'malformed_movie_external_ids',(SELECT count(*) FROM public.movie_external_ids WHERE
    (source='tmdb' AND external_id!~'^[1-9][0-9]*$') OR (source='imdb' AND external_id!~'^tt[0-9]{7,}$') OR btrim(external_id)=''),
 'blank_people_aliases',(SELECT count(*) FROM public.people_aliases WHERE btrim(alias)=''),
 'blank_genre_names',(SELECT count(*) FROM public.genres WHERE btrim(genre_name)=''),
 'merge_people_missing_targets',(SELECT count(*) FROM public.merge_people m
    LEFT JOIN public.people p1 ON p1.peopleid=m.id LEFT JOIN public.people p2 ON p2.peopleid=m.should_be_id
    WHERE p1.peopleid IS NULL OR p2.peopleid IS NULL),
 'merge_people_details',(SELECT jsonb_agg(jsonb_build_object('id',m.id,'should_be_id',m.should_be_id,
    'left_person',to_jsonb(p1),'right_person',to_jsonb(p2),
    'left_credits',(SELECT count(*) FROM public.credits c WHERE c.peopleid=m.id),
    'right_credits',(SELECT count(*) FROM public.credits c WHERE c.peopleid=m.should_be_id)))
    FROM public.merge_people m LEFT JOIN public.people p1 ON p1.peopleid=m.id LEFT JOIN public.people p2 ON p2.peopleid=m.should_be_id),
 'same_name_examples',(SELECT jsonb_agg(to_jsonb(q)) FROM (
    SELECT lower(btrim(display_name)) AS name,jsonb_agg(jsonb_build_object('id',peopleid,'born',born) ORDER BY peopleid) AS people
    FROM public.people GROUP BY 1 HAVING count(*)>1 ORDER BY 1 LIMIT 10) q),
 'feedback_columns',(SELECT jsonb_agg(jsonb_build_object('name',column_name,'type',data_type,'nullable',is_nullable,'default',column_default) ORDER BY ordinal_position)
    FROM information_schema.columns WHERE table_schema='public' AND table_name='movie_feedback')
) AS audit
) TO 'E:/chatgpt/database/project2/data/data_gaps_audit_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
