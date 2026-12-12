DO $inspect_danse$
DECLARE v_input jsonb;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 v_input:=pg_read_file('E:/chatgpt/database/project2/data/task3_danse_20261210/input.json')::jsonb;
 CREATE TEMP TABLE danse_preflight(payload jsonb) ON COMMIT DROP;
 INSERT INTO danse_preflight SELECT jsonb_build_object(
 'existing_user',(SELECT jsonb_agg(to_jsonb(u)) FROM public.forum_members u WHERE name='danse'),
 'movies',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object('tmdb_id',e.external_id,
 'credits',(SELECT jsonb_agg(to_jsonb(c)) FROM public.credits c WHERE c.movieid=m.movieid)))
 FROM public.movies m JOIN public.movie_external_ids e USING(movieid)
 WHERE e.source='tmdb' AND e.external_id IN(SELECT value->>'tmdb_id' FROM jsonb_array_elements(v_input->'movies'))),
 'people',(SELECT jsonb_agg(to_jsonb(p)) FROM public.people p),
 'aliases',(SELECT jsonb_agg(to_jsonb(a)) FROM public.people_aliases a),
 'external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e),
 'genres',(SELECT jsonb_agg(to_jsonb(g)) FROM public.genres g),
 'countries',(SELECT jsonb_agg(to_jsonb(c)) FROM public.countries c),
 'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),'users',(SELECT count(*) FROM public.forum_members),'max_memberid',(SELECT max(memberid) FROM public.forum_members)));
 COPY danse_preflight TO 'E:/chatgpt/database/project2/data/task3_danse_20261210/preflight.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $inspect_danse$;
