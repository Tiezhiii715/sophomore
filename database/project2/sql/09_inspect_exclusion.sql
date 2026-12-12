COPY (
SELECT jsonb_build_object(
 'database',current_database(),
 'movies',(SELECT count(*) FROM public.movies),
 'unresolved',(SELECT count(*) FROM public.movies WHERE movieid<=9204 AND btrim(coalesce(description,''))=''),
 'movie_fks',(SELECT jsonb_agg(jsonb_build_object('table',conrelid::regclass::text,'name',conname,'definition',pg_get_constraintdef(oid))) FROM pg_constraint WHERE contype='f' AND confrelid='public.movies'::regclass),
 'movieid_columns',(SELECT jsonb_agg(jsonb_build_object('table',table_name,'column',column_name,'type',data_type)) FROM information_schema.columns WHERE table_schema='public' AND column_name='movieid'),
 'triggers',(SELECT jsonb_agg(jsonb_build_object('table',tgrelid::regclass::text,'name',tgname)) FROM pg_trigger WHERE NOT tgisinternal AND tgrelid IN (SELECT oid FROM pg_class WHERE relnamespace='public'::regnamespace)),
 'table_counts',(SELECT jsonb_object_agg(relname,n_live_tup) FROM pg_stat_user_tables WHERE schemaname='public')
) AS preflight
) TO 'E:/chatgpt/database/project2/data/exclusion_753_preflight.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
