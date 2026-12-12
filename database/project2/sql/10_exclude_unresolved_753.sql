-- Run after 03_import_tmdb_1500.sql and 06_adjust_and_reuse_ass4.sql.
-- User authorized 2026-12-03. One DO statement is an atomic transaction.
-- Preserves a full data snapshot; does not change the source filmdb database.
DO $exclude_753$
DECLARE
    raw text; payload jsonb; item record; affected integer; remaining integer;
    before_counts jsonb; removed_counts jsonb := '{}'::jsonb; result jsonb;
    backup_name constant text := 'p2_before_exclude753_20261203';
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    PERFORM pg_advisory_xact_lock(20261203,2);
    IF to_regnamespace(backup_name) IS NOT NULL THEN
        RAISE EXCEPTION 'Exclusion backup already exists: inspect instead of rerunning';
    END IF;
    -- Stable snapshot and comparisons: prevent concurrent writes to all working tables.
    FOR item IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('LOCK TABLE public.%I IN SHARE ROW EXCLUSIVE MODE',item.tablename);
    END LOOP;
    IF (SELECT count(*) FROM public.movies)<>10704 THEN RAISE EXCEPTION 'Unexpected movie count'; END IF;
    raw := pg_read_file('E:/chatgpt/database/project2/data/exclusion_753_payload.json');
    IF encode(sha256(convert_to(raw,'UTF8')),'hex')<>'08eabb2de69720bfe12d0623a99697b3f3a6cb9727d6417ee5efe4fe078a414c' THEN
        RAISE EXCEPTION 'Exclusion payload checksum mismatch';
    END IF;
    payload := raw::jsonb;
    CREATE TEMP TABLE exclude_movies ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(payload->'movies') AS r(
            movieid integer,title text,year_released integer,country text,runtime integer,current_status text);
    ALTER TABLE exclude_movies ADD PRIMARY KEY(movieid);
    IF (SELECT count(*) FROM exclude_movies)<>753 OR EXISTS(
        SELECT 1 FROM exclude_movies t LEFT JOIN public.movies m USING(movieid)
        WHERE m.movieid IS NULL OR m.movieid>9204 OR m.title IS DISTINCT FROM t.title
          OR m.country::text IS DISTINCT FROM t.country OR m.year_released IS DISTINCT FROM t.year_released
          OR m.runtime IS DISTINCT FROM t.runtime OR btrim(coalesce(m.description,''))<>''
    ) THEN RAISE EXCEPTION 'Exact reviewed movie list no longer matches current rows'; END IF;
    IF EXISTS(SELECT movieid FROM public.movies WHERE movieid<=9204 AND btrim(coalesce(description,''))=''
              EXCEPT SELECT movieid FROM exclude_movies) THEN
        RAISE EXCEPTION 'Unresolved movie set changed';
    END IF;
    IF EXISTS(SELECT 1 FROM public.movie_external_ids JOIN exclude_movies USING(movieid))
       OR EXISTS(SELECT 1 FROM public.movie_genres JOIN exclude_movies USING(movieid))
       OR EXISTS(SELECT 1 FROM public.imported_movies JOIN exclude_movies USING(movieid)) THEN
        RAISE EXCEPTION 'A target has accepted external IDs, genres or new import membership';
    END IF;
    IF EXISTS(SELECT 1 FROM pg_constraint WHERE contype='f' AND confrelid='public.movies'::regclass
        AND conrelid NOT IN ('public.credits'::regclass,'public.alt_titles'::regclass,
          'public.movie_title_ft_index2'::regclass,'public.movie_external_ids'::regclass,
          'public.movie_genres'::regclass,'public.imported_movies'::regclass)) THEN
        RAISE EXCEPTION 'Unexpected dependent table; inspect before deletion';
    END IF;
    CREATE SCHEMA p2_before_exclude753_20261203;
    FOR item IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('CREATE TABLE %I.%I AS TABLE public.%I',backup_name,item.tablename,item.tablename);
    END LOOP;
    CREATE TABLE p2_before_exclude753_20261203.exclusion_manifest AS TABLE exclude_movies;
    CREATE TABLE p2_before_exclude753_20261203.exclusion_authorization(payload jsonb NOT NULL,payload_sha256 text NOT NULL);
    INSERT INTO p2_before_exclude753_20261203.exclusion_authorization VALUES(payload,'08eabb2de69720bfe12d0623a99697b3f3a6cb9727d6417ee5efe4fe078a414c');
    before_counts := jsonb_build_object('movies',(SELECT count(*) FROM public.movies),
      'old_movies',(SELECT count(*) FROM public.movies WHERE movieid<=9204),
      'new_movies',(SELECT count(*) FROM public.movies WHERE movieid>9204),
      'credits',(SELECT count(*) FROM public.credits),'alt_titles',(SELECT count(*) FROM public.alt_titles),
      'people',(SELECT count(*) FROM public.people));
    DELETE FROM public.credits c USING exclude_movies t WHERE c.movieid=t.movieid;
    GET DIAGNOSTICS affected=ROW_COUNT;
    removed_counts := removed_counts || jsonb_build_object('credits',affected);
    DELETE FROM public.alt_titles c USING exclude_movies t WHERE c.movieid=t.movieid;
    GET DIAGNOSTICS affected=ROW_COUNT;
    removed_counts := removed_counts || jsonb_build_object('alt_titles',affected);
    DELETE FROM public.movie_title_ft_index2 c USING exclude_movies t WHERE c.movieid=t.movieid;
    GET DIAGNOSTICS affected=ROW_COUNT;
    removed_counts := removed_counts || jsonb_build_object('movie_title_ft_index2',affected);
    DELETE FROM public.movies m USING exclude_movies t WHERE m.movieid=t.movieid;
    GET DIAGNOSTICS affected=ROW_COUNT;
    IF affected<>753 THEN RAISE EXCEPTION 'Expected 753 movie deletions, got %',affected; END IF;
    removed_counts := removed_counts || jsonb_build_object('movies',affected);
    -- Compare every retained row of every public table with the snapshot, both directions.
    FOR item IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        IF item.tablename IN ('movies','credits','alt_titles','movie_title_ft_index2') THEN
            EXECUTE format('SELECT count(*) FROM ((SELECT * FROM %I.%I b WHERE NOT EXISTS '
                ||'(SELECT 1 FROM exclude_movies t WHERE t.movieid=b.movieid) EXCEPT ALL TABLE public.%I) '
                ||'UNION ALL (TABLE public.%I EXCEPT ALL SELECT * FROM %I.%I b WHERE NOT EXISTS '
                ||'(SELECT 1 FROM exclude_movies t WHERE t.movieid=b.movieid))) differences',
                backup_name,item.tablename,item.tablename,item.tablename,backup_name,item.tablename) INTO affected;
        ELSE
            EXECUTE format('SELECT count(*) FROM ((TABLE %I.%I EXCEPT ALL TABLE public.%I) UNION ALL '
                ||'(TABLE public.%I EXCEPT ALL TABLE %I.%I)) differences',
                backup_name,item.tablename,item.tablename,item.tablename,backup_name,item.tablename) INTO affected;
        END IF;
        IF affected<>0 THEN RAISE EXCEPTION 'Unexpected retained row changes in %',item.tablename; END IF;
    END LOOP;
    IF (SELECT count(*) FROM public.movies)<>9951
      OR (SELECT count(*) FROM public.movies WHERE movieid<=9204)<>8451
      OR (SELECT count(*) FROM public.movies WHERE movieid>9204)<>1500
      OR EXISTS(SELECT 1 FROM public.movies JOIN exclude_movies USING(movieid))
      OR EXISTS(SELECT 1 FROM public.movies WHERE btrim(coalesce(description,''))='')
      OR (SELECT count(*) FROM public.movie_external_ids)<>19893
      OR (SELECT count(*) FROM public.movie_genres)<>3967 THEN
        RAISE EXCEPTION 'Final exclusion counts failed';
    END IF;
    result := jsonb_build_object('verified_at',clock_timestamp(),'database',current_database(),
      'backup_schema',backup_name,'payload_sha256','08eabb2de69720bfe12d0623a99697b3f3a6cb9727d6417ee5efe4fe078a414c',
      'before',before_counts,'deleted',removed_counts,'reason_counts',payload->'counts',
      'after',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),
        'old_movies',(SELECT count(*) FROM public.movies WHERE movieid<=9204),
        'new_movies',(SELECT count(*) FROM public.movies WHERE movieid>9204),
        'credits',(SELECT count(*) FROM public.credits),'alt_titles',(SELECT count(*) FROM public.alt_titles),
        'people',(SELECT count(*) FROM public.people),
        'movies_with_description',(SELECT count(*) FROM public.movies WHERE btrim(coalesce(description,''))<>''),
        'external_id_rows',(SELECT count(*) FROM public.movie_external_ids),
        'movie_genre_links',(SELECT count(*) FROM public.movie_genres)),
      'all_retained_rows_and_unrelated_tables_unchanged',true,
      'deleted_ids',(SELECT jsonb_agg(movieid ORDER BY movieid) FROM exclude_movies));
    CREATE TABLE p2_before_exclude753_20261203.exclusion_verification(verification jsonb NOT NULL);
    INSERT INTO p2_before_exclude753_20261203.exclusion_verification VALUES(result);
    RAISE NOTICE 'Verified deletion of 753 original movies; 8451 originals + 1500 new = 9951. Full data snapshot: %',backup_name;
END
$exclude_753$;
