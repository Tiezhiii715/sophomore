-- Authorized enrichment: fill genres and missing director/cast roles for retained originals.
-- One atomic statement. Existing movies, people, and credits are preserved; no person merges.
DO $enrich_originals$
DECLARE
    v_raw text; v_payload jsonb; v_snapshot jsonb; v_person record; v_table record;
    v_pid integer; v_next_pid integer; v_count integer; v_alias text;
    v_created integer := 0; v_reused integer := 0; v_genres integer; v_credits integer;
    v_before jsonb; v_after jsonb; v_result jsonb;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    PERFORM pg_advisory_xact_lock(20261204,2);
    IF to_regnamespace('p2_before_enrich20261204') IS NOT NULL THEN
        RAISE EXCEPTION 'Enrichment backup already exists; inspect completed state before rerunning';
    END IF;
    FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('LOCK TABLE public.%I IN SHARE ROW EXCLUSIVE MODE',v_table.tablename);
    END LOOP;
    v_raw:=pg_read_file('E:/chatgpt/database/project2/data/old_movie_enrichment_payload.json');
    IF encode(sha256(convert_to(v_raw,'UTF8')),'hex')<>'d3b3add87b2185dbb853153194a19e5b9729569bfa1fe3d0aea68fab224eb90e' THEN
        RAISE EXCEPTION 'Enrichment payload checksum mismatch';
    END IF;
    v_payload:=v_raw::jsonb;
    IF encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/people_before_enrichment_20261204.csv'),'UTF8')),'hex')<>v_payload->>'snapshot_sha256' THEN
        RAISE EXCEPTION 'Identity snapshot checksum mismatch';
    END IF;
    CREATE TEMP TABLE enrichment_snapshot(snapshot jsonb) ON COMMIT DROP;
    COPY enrichment_snapshot FROM 'E:/chatgpt/database/project2/data/people_before_enrichment_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
    SELECT snapshot INTO STRICT v_snapshot FROM enrichment_snapshot;
    IF v_snapshot->>'database'<>'project2' OR (SELECT count(*) FROM public.movies)<>9951
        OR (SELECT count(*) FROM public.movies WHERE movieid<=9204)<>8451 THEN
        RAISE EXCEPTION 'Movie population differs from reviewed state';
    END IF;
    IF EXISTS(TABLE public.people EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.people,v_snapshot->'people'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.people,v_snapshot->'people') EXCEPT TABLE public.people)
       OR EXISTS(TABLE public.credits EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.credits,v_snapshot->'credits'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.credits,v_snapshot->'credits') EXCEPT TABLE public.credits)
       OR EXISTS(TABLE public.people_external_ids EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.people_external_ids,v_snapshot->'external_people'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.people_external_ids,v_snapshot->'external_people') EXCEPT TABLE public.people_external_ids) THEN
        RAISE EXCEPTION 'People, credits or identity mappings changed after preparation';
    END IF;
    CREATE TEMP TABLE enrich_movies ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_payload->'movies')
        AS r(movieid integer,tmdb_id integer,title text,genres jsonb,genre_source text,directors jsonb,actors jsonb);
    ALTER TABLE enrich_movies ADD PRIMARY KEY(movieid);
    IF (SELECT count(*) FROM enrich_movies)<>8451 OR EXISTS(
        SELECT 1 FROM enrich_movies e LEFT JOIN public.movies m USING(movieid)
        LEFT JOIN public.movie_external_ids x ON x.movieid=e.movieid AND x.source='tmdb'
        WHERE m.movieid IS NULL OR m.movieid>9204 OR m.title<>e.title
           OR x.external_id IS DISTINCT FROM e.tmdb_id::text OR jsonb_array_length(e.genres)=0) THEN
        RAISE EXCEPTION 'Old movie/genre/source correspondence failed';
    END IF;
    IF EXISTS(SELECT 1 FROM enrich_movies e CROSS JOIN LATERAL jsonb_array_elements_text(e.genres) label
        LEFT JOIN public.genres g ON g.genre_name=label WHERE g.genreid IS NULL) THEN
        RAISE EXCEPTION 'Unexpected genre outside reviewed 19-label vocabulary';
    END IF;
    CREATE TEMP TABLE enrich_people ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_payload->'people')
        AS r(id integer,name text,aliases jsonb,born integer,died integer,gender text,imdb_id text,existing_peopleid integer);
    ALTER TABLE enrich_people ADD PRIMARY KEY(id);
    CREATE TEMP TABLE enrich_credits ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_payload->'credits')
        AS r(movieid integer,source_peopleid integer,credited_as text);
    IF EXISTS(SELECT 1 FROM enrich_credits c LEFT JOIN enrich_movies m USING(movieid)
       LEFT JOIN enrich_people p ON p.id=c.source_peopleid WHERE m.movieid IS NULL OR p.id IS NULL
       OR c.credited_as NOT IN ('A','D')) THEN RAISE EXCEPTION 'Unresolved target credit'; END IF;
    IF EXISTS(SELECT 1 FROM enrich_credits c JOIN public.credits b
       ON b.movieid=c.movieid AND b.credited_as=c.credited_as) THEN
        RAISE EXCEPTION 'A reviewed empty movie role now contains credits';
    END IF;
    CREATE SCHEMA p2_before_enrich20261204;
    FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('CREATE TABLE p2_before_enrich20261204.%I AS TABLE public.%I',v_table.tablename,v_table.tablename);
    END LOOP;
    CREATE TABLE p2_before_enrich20261204.enrichment_payload(payload jsonb NOT NULL,payload_sha256 text NOT NULL);
    INSERT INTO p2_before_enrich20261204.enrichment_payload VALUES(v_payload,'d3b3add87b2185dbb853153194a19e5b9729569bfa1fe3d0aea68fab224eb90e');
    v_before:=jsonb_build_object('people',(SELECT count(*) FROM public.people),'credits',(SELECT count(*) FROM public.credits),
       'movie_genre_links',(SELECT count(*) FROM public.movie_genres),'people_external_ids',(SELECT count(*) FROM public.people_external_ids));
    CREATE TEMP TABLE enrich_person_map(source_peopleid integer PRIMARY KEY,peopleid integer NOT NULL UNIQUE) ON COMMIT DROP;
    SELECT coalesce(max(peopleid),0) INTO v_next_pid FROM public.people;
    FOR v_person IN SELECT * FROM enrich_people ORDER BY id LOOP
        SELECT peopleid INTO v_pid FROM public.people_external_ids WHERE source='tmdb' AND external_id=v_person.id::text;
        IF v_pid IS NOT NULL THEN
            IF v_pid IS DISTINCT FROM v_person.existing_peopleid THEN RAISE EXCEPTION 'External identity changed: %',v_person.id; END IF;
            v_reused:=v_reused+1;
        ELSE
            v_pid:=v_person.existing_peopleid;
            IF v_pid IS NULL THEN
                IF btrim(coalesce(v_person.name,''))='' THEN RAISE EXCEPTION 'Empty new person name'; END IF;
                v_next_pid:=v_next_pid+1; v_pid:=v_next_pid;
                INSERT INTO public.people(peopleid,first_name,surname,born,died,gender,display_name)
                    VALUES(v_pid,NULL,NULL,v_person.born,v_person.died,coalesce(v_person.gender,'?'),v_person.name);
                v_created:=v_created+1;
            ELSE
                IF NOT EXISTS(SELECT 1 FROM public.people WHERE peopleid=v_pid)
                   OR EXISTS(SELECT 1 FROM public.people_external_ids WHERE source='tmdb' AND peopleid=v_pid) THEN
                    RAISE EXCEPTION 'Reuse target unavailable: %',v_pid;
                END IF;
                v_reused:=v_reused+1;
            END IF;
            INSERT INTO public.people_external_ids VALUES('tmdb',v_person.id::text,v_pid);
        END IF;
        IF coalesce(v_person.imdb_id,'')<>'' THEN
            IF EXISTS(SELECT 1 FROM public.people_external_ids e WHERE e.source='imdb' AND
                ((e.external_id=v_person.imdb_id AND e.peopleid<>v_pid) OR (e.peopleid=v_pid AND e.external_id<>v_person.imdb_id))) THEN
                RAISE EXCEPTION 'IMDb person identity conflict: %',v_person.imdb_id;
            END IF;
            INSERT INTO public.people_external_ids VALUES('imdb',v_person.imdb_id,v_pid) ON CONFLICT DO NOTHING;
        END IF;
        INSERT INTO enrich_person_map VALUES(v_person.id,v_pid);
        FOR v_alias IN SELECT v_person.name UNION SELECT jsonb_array_elements_text(v_person.aliases) LOOP
            IF btrim(coalesce(v_alias,''))<>'' THEN
                INSERT INTO public.people_aliases VALUES(v_pid,v_alias) ON CONFLICT DO NOTHING;
            END IF;
        END LOOP;
    END LOOP;
    INSERT INTO public.movie_genres(movieid,genreid)
        SELECT DISTINCT e.movieid,g.genreid FROM enrich_movies e CROSS JOIN LATERAL jsonb_array_elements_text(e.genres) label
        JOIN public.genres g ON g.genre_name=label ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_genres=ROW_COUNT;
    INSERT INTO public.credits(movieid,peopleid,credited_as)
        SELECT DISTINCT c.movieid,p.peopleid,c.credited_as FROM enrich_credits c JOIN enrich_person_map p USING(source_peopleid)
        ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_credits=ROW_COUNT;
    -- Preserve the complete movie table and all pre-existing person/credit/genre rows.
    IF EXISTS(TABLE public.movies EXCEPT TABLE p2_before_enrich20261204.movies)
       OR EXISTS(TABLE p2_before_enrich20261204.movies EXCEPT TABLE public.movies)
       OR EXISTS(TABLE p2_before_enrich20261204.people EXCEPT TABLE public.people)
       OR EXISTS(TABLE p2_before_enrich20261204.credits EXCEPT TABLE public.credits)
       OR EXISTS(TABLE p2_before_enrich20261204.movie_genres EXCEPT TABLE public.movie_genres)
       OR EXISTS(TABLE public.movie_external_ids EXCEPT TABLE p2_before_enrich20261204.movie_external_ids)
       OR EXISTS(TABLE p2_before_enrich20261204.movie_external_ids EXCEPT TABLE public.movie_external_ids)
       OR EXISTS(SELECT * FROM public.credits WHERE movieid>9204 EXCEPT SELECT * FROM p2_before_enrich20261204.credits WHERE movieid>9204)
       OR EXISTS(SELECT * FROM public.movie_genres WHERE movieid>9204 EXCEPT SELECT * FROM p2_before_enrich20261204.movie_genres WHERE movieid>9204)
       OR EXISTS(TABLE public.genres EXCEPT TABLE p2_before_enrich20261204.genres)
       OR EXISTS(TABLE p2_before_enrich20261204.genres EXCEPT TABLE public.genres) THEN
        RAISE EXCEPTION 'Preservation verification failed';
    END IF;
    IF EXISTS(SELECT 1 FROM public.movies m WHERE NOT EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid))
       OR EXISTS(SELECT 1 FROM public.movies m WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='D'))
       OR (SELECT coalesce(array_agg(movieid ORDER BY movieid),ARRAY[]::integer[]) FROM public.movies m
            WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A'))<>ARRAY[2498,2601,8284] THEN
        RAISE EXCEPTION 'Final genre/director/cast coverage differs from reviewed exceptions';
    END IF;
    v_after:=jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),
        'credits',(SELECT count(*) FROM public.credits),'movie_genre_links',(SELECT count(*) FROM public.movie_genres),
        'people_external_ids',(SELECT count(*) FROM public.people_external_ids),
        'old_with_genres',(SELECT count(*) FROM public.movies WHERE movieid<=9204),
        'old_with_directors',(SELECT count(*) FROM public.movies WHERE movieid<=9204),
        'old_without_cast',(SELECT count(*) FROM public.movies m WHERE movieid<=9204 AND NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A')));
    v_result:=jsonb_build_object('executed_at',clock_timestamp(),'database',current_database(),'before',v_before,'after',v_after,
        'inserted_genre_links',v_genres,'inserted_credits',v_credits,'created_people',v_created,'reused_people',v_reused,
        'preserved_existing_movies_people_and_credits',true,'new_movie_data_and_links_unchanged',true,
        'cast_exceptions',v_payload#>'{web_supplements,cast_exceptions}',
        'deferred_credit_count',jsonb_array_length(v_payload->'deferred_credits'),
        'existing_person_merges_performed',0,'backup_schema','p2_before_enrich20261204');
    CREATE TABLE p2_before_enrich20261204.enrichment_verification(verification jsonb NOT NULL);
    INSERT INTO p2_before_enrich20261204.enrichment_verification VALUES(v_result);
    RAISE NOTICE 'Old movie enrichment verified: %',v_result;
END
$enrich_originals$;
