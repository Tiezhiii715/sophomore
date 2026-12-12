-- Current-state evidence after the authorized adjustment. Historical import logs stay unchanged.
COPY (
SELECT jsonb_build_object(
    'checked_at',clock_timestamp(),'database',current_database(),
    'total_movies',(SELECT count(*) FROM public.movies),
    'genre_ids',(SELECT jsonb_agg(to_jsonb(g) ORDER BY genreid) FROM public.genres g),
    'genre_sequence_last',(SELECT last_value FROM public.genres_genreid_seq),
    'genre_sequence_called',(SELECT is_called FROM public.genres_genreid_seq),
    'movie_genre_links',(SELECT count(*) FROM public.movie_genres),
    'movie_countries_removed',to_regclass('public.movie_countries') IS NULL,
    'original_movies_with_description',(SELECT count(*) FROM public.movies WHERE movieid<=9204 AND btrim(coalesce(description,''))<>''),
    'new_movies_with_description',(SELECT count(*) FROM public.movies WHERE movieid>9204 AND btrim(coalesce(description,''))<>''),
    'original_movies_without_description',(SELECT count(*) FROM public.movies WHERE movieid<=9204 AND btrim(coalesce(description,''))=''),
    'external_id_counts',(SELECT jsonb_object_agg(source,n) FROM (SELECT source,count(*) AS n FROM public.movie_external_ids GROUP BY source) c),
    'external_id_counts_original',(SELECT jsonb_object_agg(source,n) FROM (SELECT source,count(*) AS n FROM public.movie_external_ids WHERE movieid<=9204 GROUP BY source) c),
    'new_recent_cn_single_country',(SELECT count(*) FROM public.movies WHERE movieid>9204 AND year_released>=2024 AND country='cn'),
    'new_movie_rows_unchanged',NOT EXISTS(
        SELECT movieid,title,country,year_released,runtime,description FROM p2_before_adjust20261203.movies WHERE movieid>9204
        EXCEPT SELECT movieid,title,country,year_released,runtime,description FROM public.movies
    )
) AS verification
) TO 'E:/chatgpt/database/project2/data/adjustment_verification.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');

SELECT genreid,genre_name FROM public.genres ORDER BY genreid;
