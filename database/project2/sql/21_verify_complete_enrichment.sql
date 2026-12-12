COPY (
SELECT jsonb_build_object('checked_at',clock_timestamp(),'database',current_database(),
 'movies',(SELECT count(*) FROM public.movies),'old_movies',(SELECT count(*) FROM public.movies WHERE movieid<=9204),
 'new_movies',(SELECT count(*) FROM public.movies WHERE movieid>9204),
 'movies_with_genres',(SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid)),
 'movies_with_directors',(SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='D')),
 'movies_with_cast',(SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A')),
 'old_movies_with_cast',(SELECT count(*) FROM public.movies m WHERE movieid<=9204 AND EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A')),
 'people',(SELECT count(*) FROM public.people),'credits',(SELECT count(*) FROM public.credits),
 'genre_links',(SELECT count(*) FROM public.movie_genres),
 'created_people',(SELECT count(*) FROM public.people WHERE peopleid NOT IN (SELECT peopleid FROM p2_before_enrich20261204.people)),
 'new_credits',(SELECT count(*) FROM (TABLE public.credits EXCEPT TABLE p2_before_enrich20261204.credits) q),
 'people_external_ids',(SELECT jsonb_object_agg(source,n) FROM (SELECT source,count(*) AS n FROM public.people_external_ids GROUP BY source) q),
 'cast_exceptions',(SELECT jsonb_agg(to_jsonb(q)) FROM (SELECT movieid,title,year_released FROM public.movies m WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A') ORDER BY movieid) q),
 'original_existing_people_preserved',NOT EXISTS(TABLE p2_before_enrich20261204.people EXCEPT TABLE public.people),
 'original_existing_credits_preserved',NOT EXISTS(TABLE p2_before_enrich20261204.credits EXCEPT TABLE public.credits),
 'movie_rows_unchanged',NOT EXISTS(TABLE public.movies EXCEPT TABLE p2_before_enrich20261204.movies) AND NOT EXISTS(TABLE p2_before_enrich20261204.movies EXCEPT TABLE public.movies),
 'new_film_credits_unchanged',NOT EXISTS(SELECT * FROM public.credits WHERE movieid>9204 EXCEPT SELECT * FROM p2_before_enrich20261204.credits WHERE movieid>9204)
    AND NOT EXISTS(SELECT * FROM p2_before_enrich20261204.credits WHERE movieid>9204 EXCEPT SELECT * FROM public.credits WHERE movieid>9204),
 'orphan_credit_movies',(SELECT count(*) FROM public.credits c WHERE NOT EXISTS(SELECT 1 FROM public.movies m WHERE m.movieid=c.movieid)),
 'orphan_credit_people',(SELECT count(*) FROM public.credits c WHERE NOT EXISTS(SELECT 1 FROM public.people p WHERE p.peopleid=c.peopleid)),
 'backup_schema','p2_before_enrich20261204','person_merges_performed',0
) AS verification
) TO 'E:/chatgpt/database/project2/data/complete_enrichment_verification_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
