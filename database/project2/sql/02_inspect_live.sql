SELECT current_database() AS db,
 (SELECT count(*) FROM public.movies) AS movies,
 (SELECT count(*) FROM public.people) AS people,
 (SELECT count(*) FROM public.credits) AS credits,
 (SELECT string_agg(column_name || ':' || data_type || ':' || is_nullable, ', ' ORDER BY ordinal_position)
    FROM information_schema.columns WHERE table_schema='public' AND table_name='movies') AS movie_columns;
SELECT table_name, column_name, data_type, character_maximum_length, is_nullable
FROM information_schema.columns WHERE table_schema='public' AND table_name IN ('people','countries','credits') ORDER BY table_name,ordinal_position;
