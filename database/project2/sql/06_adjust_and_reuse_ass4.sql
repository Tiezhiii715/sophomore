-- Authorized schema simplification and Assignment 4 metadata reuse.
-- A complete DO statement is one atomic transaction; all source values stay data.
DO $adjust_project2$
DECLARE
    payload jsonb; raw text; item record;
    link_count integer; copied integer; mapped integer;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    PERFORM pg_advisory_xact_lock(20261203,2);
    LOCK TABLE public.movies,public.genres,public.movie_genres,public.movie_external_ids
        IN SHARE ROW EXCLUSIVE MODE;
    raw:=pg_read_file('E:/chatgpt/database/project2/data/ass4_reuse_payload.json');
    IF encode(sha256(convert_to(raw,'UTF8')),'hex')<>'00b012b710992582fce97cd0e869293440b187f92b94a11219a000795c08bfb4' THEN
        RAISE EXCEPTION 'Reuse payload SHA-256 mismatch';
    END IF;
    payload:=raw::jsonb;
    IF (SELECT count(*) FROM public.movies)<>10704 THEN RAISE EXCEPTION 'Unexpected movie count'; END IF;
    IF (SELECT md5(string_agg(concat_ws('|',movieid,title,country::text,year_released,
          coalesce(runtime::text,'~')),E'\n' ORDER BY movieid)) FROM public.movies WHERE movieid<=9204)
          IS DISTINCT FROM payload->>'expected_movies_md5' THEN
        RAISE EXCEPTION 'Baseline movie attributes changed';
    END IF;
    IF to_regnamespace('p2_before_adjust20261203') IS NULL THEN
        CREATE SCHEMA p2_before_adjust20261203;
        FOR item IN SELECT tablename FROM pg_tables WHERE schemaname='public' LOOP
            EXECUTE format('CREATE TABLE p2_before_adjust20261203.%I AS TABLE public.%I',item.tablename,item.tablename);
        END LOOP;
    END IF;

    -- Give the current 19 labels stable, compact alphabetical ids.
    IF (SELECT count(*) FROM public.genres)<>19 OR EXISTS(SELECT 1 FROM public.genres WHERE genreid<=0) THEN
        RAISE EXCEPTION 'Inspect the changed genre vocabulary before renumbering';
    END IF;
    SELECT count(*) INTO link_count FROM public.movie_genres;
    CREATE TEMP TABLE genre_remap ON COMMIT DROP AS
        SELECT genreid AS old_id,row_number() OVER(ORDER BY genre_name)::integer AS new_id,genre_name
        FROM public.genres;
    IF to_regclass('p2_before_adjust20261203.genre_remap') IS NULL THEN
        CREATE TABLE p2_before_adjust20261203.genre_remap AS TABLE genre_remap;
    END IF;
    -- Cascading updates preserve every movie/genre association in both stages.
    FOR item IN SELECT conname FROM pg_constraint WHERE contype='f'
        AND conrelid='public.movie_genres'::regclass AND confrelid='public.genres'::regclass LOOP
        EXECUTE format('ALTER TABLE public.movie_genres DROP CONSTRAINT %I',item.conname);
    END LOOP;
    ALTER TABLE public.movie_genres ADD CONSTRAINT movie_genres_genreid_fkey
        FOREIGN KEY(genreid) REFERENCES public.genres(genreid) ON UPDATE CASCADE;
    UPDATE public.genres SET genreid=-genreid WHERE genreid>0;
    UPDATE public.genres g SET genreid=r.new_id FROM genre_remap r WHERE g.genreid=-r.old_id;
    PERFORM setval(pg_get_serial_sequence('public.genres','genreid'),19,true);
    IF (SELECT array_agg(genreid ORDER BY genreid) FROM public.genres)
        IS DISTINCT FROM ARRAY(SELECT generate_series(1,19)) THEN RAISE EXCEPTION 'Genre numbering check failed'; END IF;
    IF (SELECT count(*) FROM public.movie_genres)<>link_count OR EXISTS(
        SELECT mg.movieid,g.genre_name FROM p2_before_adjust20261203.movie_genres mg
            JOIN p2_before_adjust20261203.genres g USING(genreid)
        EXCEPT SELECT mg.movieid,g.genre_name FROM public.movie_genres mg JOIN public.genres g USING(genreid)
    ) THEN RAISE EXCEPTION 'A movie genre association was changed'; END IF;

    -- Keep the existing, foreign-key-checked country field in movies.
    -- The full source countries remain in the input payload and backup schema.
    DROP TABLE IF EXISTS public.movie_countries;

    CREATE TEMP TABLE old_plots_reuse ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(payload->'rows') AS r(
            movieid integer,tmdb_id integer,imdb_id text,baseline_title text,
            baseline_year integer,summary text,source text);
    CREATE UNIQUE INDEX ON old_plots_reuse(movieid);
    CREATE UNIQUE INDEX ON old_plots_reuse(tmdb_id);
    IF (SELECT count(*) FROM old_plots_reuse)<>8451 OR EXISTS(
        SELECT 1 FROM old_plots_reuse r LEFT JOIN public.movies m USING(movieid)
        WHERE m.movieid IS NULL OR m.movieid>9204 OR m.title<>r.baseline_title
            OR m.year_released<>r.baseline_year OR btrim(coalesce(r.summary,''))=''
    ) THEN RAISE EXCEPTION 'Original movie/summary correspondence failed'; END IF;
    CREATE TEMP TABLE old_ids_reuse ON COMMIT DROP AS
        SELECT 'tmdb'::text AS source,tmdb_id::text AS external_id,movieid FROM old_plots_reuse
        UNION ALL SELECT 'imdb',imdb_id,movieid FROM old_plots_reuse WHERE coalesce(imdb_id,'')<>'';
    IF EXISTS(SELECT 1 FROM old_ids_reuse r JOIN public.movie_external_ids e ON e.source=r.source
         AND ((e.external_id=r.external_id AND e.movieid<>r.movieid)
              OR (e.movieid=r.movieid AND e.external_id<>r.external_id))) THEN
        RAISE EXCEPTION 'Existing external identity mapping conflicts with reuse data';
    END IF;
    INSERT INTO public.movie_external_ids SELECT source,external_id,movieid FROM old_ids_reuse
        ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS mapped=ROW_COUNT;
    UPDATE public.movies m SET description=r.summary FROM old_plots_reuse r
        WHERE m.movieid=r.movieid AND btrim(coalesce(m.description,''))='';
    GET DIAGNOSTICS copied=ROW_COUNT;
    IF (SELECT count(*) FROM public.movie_external_ids WHERE source='tmdb')<>9951
        OR (SELECT count(*) FROM public.movies WHERE btrim(coalesce(description,''))<>'')<>9951
        OR to_regclass('public.movie_countries') IS NOT NULL THEN
        RAISE EXCEPTION 'Final adjustment verification failed';
    END IF;
    IF EXISTS(SELECT 1 FROM (
        SELECT movieid,title,country,year_released,runtime,description
        FROM p2_before_adjust20261203.movies WHERE movieid>9204
        EXCEPT SELECT movieid,title,country,year_released,runtime,description FROM public.movies
    ) q) THEN RAISE EXCEPTION 'A newly imported movie was changed'; END IF;
    RAISE NOTICE 'Adjustment verified: genres 1-19; movie genres %; old plots copied %; external mappings inserted %',link_count,copied,mapped;
END
$adjust_project2$;
