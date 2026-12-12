-- Read-only: authoritative results are stored in the database, not hard-coded here.
SELECT run_id, details->>'inserted_movies' AS new_movies,
       details->>'inserted_people' AS new_people,
       details->>'inserted_credits' AS new_credits,
       details->>'total_movies' AS total_movies,
       details->>'complete_movies' AS complete_movies,
       coalesce(details->>'recent_cn_single_country',details->>'recent_cn_including_coproductions') AS recent_cn_at_run,
       details->>'original_rows_preserved' AS baseline_preserved
FROM public.import_runs ORDER BY run_id;

SELECT m.movieid,m.title,m.year_released,
    string_agg(DISTINCT g.genre_name,', ' ORDER BY g.genre_name) AS genres,
    length(m.description) AS description_chars,
    count(DISTINCT c.peopleid) FILTER(WHERE c.credited_as='D') AS directors,
    count(DISTINCT c.peopleid) FILTER(WHERE c.credited_as='A') AS actors
FROM public.movies m JOIN public.movie_genres mg USING(movieid)
JOIN public.genres g USING(genreid) JOIN public.credits c USING(movieid)
WHERE m.title IN ('哪吒之魔童闹海','热辣滚烫','飞驰人生2','抓娃娃','好东西','南京照相馆')
GROUP BY m.movieid,m.title,m.year_released,m.description ORDER BY m.movieid;

SELECT 'movies' AS object,count(*) AS rows FROM public.movies
UNION ALL SELECT 'people',count(*) FROM public.people
UNION ALL SELECT 'credits',count(*) FROM public.credits
UNION ALL SELECT 'genres',count(*) FROM public.genres
UNION ALL SELECT 'movie_genres',count(*) FROM public.movie_genres
UNION ALL SELECT 'countries',count(*) FROM public.countries
UNION ALL SELECT 'movie_external_ids',count(*) FROM public.movie_external_ids
UNION ALL SELECT 'people_external_ids',count(*) FROM public.people_external_ids
UNION ALL SELECT 'people_aliases',count(*) FROM public.people_aliases
UNION ALL SELECT 'alt_titles',count(*) FROM public.alt_titles
ORDER BY object;
