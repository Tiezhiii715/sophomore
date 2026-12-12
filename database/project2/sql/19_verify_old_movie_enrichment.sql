COPY (
 SELECT verification || jsonb_build_object('committed_checked_at',clock_timestamp(),
   'committed_total_movies',(SELECT count(*) FROM public.movies),
   'committed_movies_with_genres',(SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid)),
   'committed_movies_with_directors',(SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='D')),
   'committed_movies_with_cast',(SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A')),
   'people_id_counts',(SELECT jsonb_object_agg(source,n) FROM (SELECT source,count(*) AS n FROM public.people_external_ids GROUP BY source) x),
   'cast_exception_movies',(SELECT jsonb_agg(to_jsonb(q)) FROM (SELECT movieid,title,year_released FROM public.movies m
        WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A') ORDER BY movieid) q)
 ) AS verification FROM p2_before_enrich20261204.enrichment_verification
) TO 'E:/chatgpt/database/project2/data/old_movie_enrichment_verification.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
