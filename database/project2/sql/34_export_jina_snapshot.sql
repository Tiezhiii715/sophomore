-- Read-only fresh snapshot; original vectors are fingerprinted and preserved.
DO $export_similarity$
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 IF (SELECT count(*) FROM public.movies)<>9951 THEN RAISE EXCEPTION 'Movie count changed'; END IF;
 COPY (
  SELECT jsonb_build_object(
   'database',current_database(),'exported_at',clock_timestamp(),
   'old_feature_rows',(SELECT count(*) FROM p2_similarity_trial20261204.features),
   'old_embedding_fingerprint',(SELECT md5(string_agg(movieid::text||':'||embedding::text,E'\n' ORDER BY movieid)) FROM p2_similarity_trial20261204.features),
   'old_feature_fingerprint',(SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) FROM p2_similarity_trial20261204.features f),
   'extensions',(SELECT jsonb_agg(jsonb_build_object('name',name,'default_version',default_version,'installed_version',installed_version))
      FROM pg_available_extensions WHERE name='vector'),
   'genres',(SELECT jsonb_agg(to_jsonb(g) ORDER BY genreid) FROM public.genres g),
   'movies',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object(
     'genreids',(SELECT jsonb_agg(genreid ORDER BY genreid) FROM public.movie_genres g WHERE g.movieid=m.movieid),
     'directors',(SELECT jsonb_agg(jsonb_build_object('peopleid',p.peopleid,'name',p.display_name) ORDER BY p.peopleid)
       FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=m.movieid AND c.credited_as='D'),
     'aliases',(SELECT jsonb_agg(title ORDER BY title) FROM public.alt_titles a WHERE a.movieid=m.movieid),
     'tmdb_id',(SELECT external_id FROM public.movie_external_ids e WHERE e.movieid=m.movieid AND e.source='tmdb')
    ) ORDER BY movieid) FROM public.movies m),
   'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),
      'credits',(SELECT count(*) FROM public.credits),'movie_genres',(SELECT count(*) FROM public.movie_genres))
  ) AS snapshot
 ) TO 'E:/chatgpt/database/project2/data/jina_vectors_20261205/source_snapshot.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$export_similarity$;
