-- Export public movie metadata and audit results to a local evidence CSV.
-- This COPY runs on the local PostgreSQL server, using the authorized project folder.
COPY (
SELECT jsonb_build_object(
    'checked_on',current_date,
    'database',current_database(),
    'import_runs',(SELECT jsonb_agg(to_jsonb(r) ORDER BY run_id) FROM public.import_runs r),
    'table_counts',(SELECT jsonb_object_agg(name,n) FROM (
        SELECT 'movies' AS name,count(*) AS n FROM public.movies
        UNION ALL SELECT 'people',count(*) FROM public.people
        UNION ALL SELECT 'credits',count(*) FROM public.credits
        UNION ALL SELECT 'genres',count(*) FROM public.genres
        UNION ALL SELECT 'movie_genres',count(*) FROM public.movie_genres
        UNION ALL SELECT 'countries',count(*) FROM public.countries
        UNION ALL SELECT 'alt_titles',count(*) FROM public.alt_titles
        UNION ALL SELECT 'movie_external_ids',count(*) FROM public.movie_external_ids
        UNION ALL SELECT 'people_external_ids',count(*) FROM public.people_external_ids
        UNION ALL SELECT 'people_aliases',count(*) FROM public.people_aliases
    ) counts),
    'missing_required_fields',(SELECT count(*) FROM public.imported_movies i JOIN public.movies m USING(movieid)
        WHERE btrim(coalesce(m.title,''))='' OR m.year_released IS NULL
        OR btrim(coalesce(m.description,''))=''
        OR NOT EXISTS(SELECT 1 FROM public.countries x WHERE x.country_code=m.country)
        OR NOT EXISTS(SELECT 1 FROM public.movie_genres x WHERE x.movieid=m.movieid)
        OR NOT EXISTS(SELECT 1 FROM public.credits x WHERE x.movieid=m.movieid AND x.credited_as='D')
        OR NOT EXISTS(SELECT 1 FROM public.credits x WHERE x.movieid=m.movieid AND x.credited_as='A')),
    'samples',(SELECT jsonb_agg(to_jsonb(sample) ORDER BY movieid) FROM (
        SELECT m.movieid,m.title,m.year_released,
            (SELECT string_agg(g.genre_name,', ' ORDER BY g.genre_name)
             FROM public.movie_genres mg JOIN public.genres g USING(genreid) WHERE mg.movieid=m.movieid) AS genres,
            length(m.description) AS description_characters,
            (SELECT count(*) FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='D') AS directors,
            (SELECT count(*) FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A') AS actors,
            m.country AS country_code
        FROM public.movies m WHERE m.title IN ('哪吒之魔童闹海','热辣滚烫','飞驰人生2','抓娃娃','好东西','南京照相馆')
    ) sample)
) AS verification
) TO 'E:/chatgpt/database/project2/data/live_verification_after_adjustment.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
