DO $inspect_yjx$
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 CREATE TEMP TABLE yjx_preflight(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_preflight SELECT jsonb_build_object(
  'existing_user',(SELECT jsonb_agg(to_jsonb(u)) FROM public.forum_members u WHERE name='yjx'),
  'movies',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object('tmdb_id',e.external_id,
    'credits',(SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('person_name',p.display_name))
     FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=m.movieid)))
   FROM public.movies m JOIN public.movie_external_ids e USING(movieid)
   WHERE e.source='tmdb' AND e.external_id IN('157336','207','15121','746','12405','313369','372058','7350','47333','770','406997','47759','145954','119892','47002','10997')),
  'named_people',(SELECT jsonb_agg(to_jsonb(p)||jsonb_build_object('external_ids',
    (SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e WHERE e.peopleid=p.peopleid)))
   FROM public.people p WHERE concat_ws(' ',p.first_name,p.surname,p.display_name) ILIKE ANY(ARRAY['%gainsbourg%','%vivien%','%费雯%','%甘斯布%'])),
  'genres',(SELECT jsonb_agg(to_jsonb(g)) FROM public.genres g),
  'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'users',(SELECT count(*) FROM public.forum_members)));
 COPY yjx_preflight TO 'E:/chatgpt/database/project2/data/task3_yjx_20261206/preflight.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $inspect_yjx$;
