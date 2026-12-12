DO $inspect_yjx_additional$
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 CREATE TEMP TABLE yjx_additional_lookup(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_additional_lookup SELECT jsonb_build_object(
 'user',(SELECT to_jsonb(u) FROM public.forum_members u WHERE memberid=13 AND name='yjx'),
 'movies',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object('tmdb_id',e.external_id)) FROM public.movies m JOIN public.movie_external_ids e USING(movieid) WHERE e.source='tmdb' AND e.external_id IN('532753','417419','575813','278','207','13','637','28178','5528','43949','10376','365045','489','354912','14160','269149')),
 'ratings',(SELECT jsonb_agg(to_jsonb(f)) FROM public.movie_feedback f WHERE memberid=13),
 'choices',(SELECT jsonb_agg(to_jsonb(a)) FROM public.movie_feedback_aspects a WHERE memberid=13),
 'people',(SELECT jsonb_agg(to_jsonb(p)) FROM public.people p),
 'aliases',(SELECT jsonb_agg(to_jsonb(a)) FROM public.people_aliases a),
 'external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e),
 'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),'features',(SELECT count(*) FROM p2_similarity_trial20261204.features)));
 COPY yjx_additional_lookup TO 'E:/chatgpt/database/project2/data/task3_yjx_additional_20261206/preflight.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $inspect_yjx_additional$;
