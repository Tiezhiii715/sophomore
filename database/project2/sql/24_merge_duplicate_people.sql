-- User explicitly authorized removal of duplicate people on 2026-12-04.
-- Backup, relation migration, deletion, and verification are one atomic transaction.
DO $dedup_people$
DECLARE
    v_raw text; v_payload jsonb; v_snapshot jsonb; v_table record;
    v_deleted integer; v_before jsonb; v_after jsonb; v_result jsonb;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    PERFORM pg_advisory_xact_lock(20261204,3);
    IF to_regnamespace('p2_before_people_dedup20261204') IS NOT NULL THEN
        RAISE EXCEPTION 'Dedup backup already exists; inspect completed state instead of rerunning';
    END IF;
    FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('LOCK TABLE public.%I IN SHARE ROW EXCLUSIVE MODE',v_table.tablename);
    END LOOP;
    v_raw:=pg_read_file('E:/chatgpt/database/project2/data/people_dedup_payload_20261204.json');
    IF encode(sha256(convert_to(v_raw,'UTF8')),'hex')<>'a65201982a7c7215d518d8625ab5c374ced3e792a264427db375a86ca69b7ac1' THEN
        RAISE EXCEPTION 'Dedup payload checksum mismatch';
    END IF;
    v_payload:=v_raw::jsonb;
    IF encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/people_before_dedup_20261204.csv'),'UTF8')),'hex')<>v_payload->>'snapshot_sha256' THEN
        RAISE EXCEPTION 'Dedup snapshot checksum mismatch';
    END IF;
    CREATE TEMP TABLE dedup_snapshot(snapshot jsonb) ON COMMIT DROP;
    COPY dedup_snapshot FROM 'E:/chatgpt/database/project2/data/people_before_dedup_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
    SELECT snapshot INTO STRICT v_snapshot FROM dedup_snapshot;
    IF v_snapshot->>'database'<>'project2'
       OR EXISTS(TABLE public.people EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.people,v_snapshot->'people'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.people,v_snapshot->'people') EXCEPT TABLE public.people)
       OR EXISTS(TABLE public.credits EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.credits,v_snapshot->'credits'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.credits,v_snapshot->'credits') EXCEPT TABLE public.credits)
       OR EXISTS(TABLE public.people_aliases EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.people_aliases,v_snapshot->'aliases'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.people_aliases,v_snapshot->'aliases') EXCEPT TABLE public.people_aliases)
       OR EXISTS(TABLE public.people_external_ids EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.people_external_ids,v_snapshot->'external_people'))
       OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.people_external_ids,v_snapshot->'external_people') EXCEPT TABLE public.people_external_ids) THEN
        RAISE EXCEPTION 'People/relations changed since identity review';
    END IF;
    CREATE TEMP TABLE person_remap ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(v_payload->'mapping') AS r(
            drop_peopleid integer,keep_peopleid integer,drop_name text,keep_name text);
    ALTER TABLE person_remap ADD PRIMARY KEY(drop_peopleid);
    IF (SELECT count(*) FROM person_remap)<>195 OR EXISTS(
       SELECT 1 FROM person_remap m LEFT JOIN public.people p ON p.peopleid=m.drop_peopleid
       LEFT JOIN public.people k ON k.peopleid=m.keep_peopleid
       WHERE p.peopleid IS NULL OR k.peopleid IS NULL OR p.display_name<>m.drop_name OR k.display_name<>m.keep_name
       OR m.drop_peopleid=m.keep_peopleid OR EXISTS(SELECT 1 FROM person_remap n WHERE n.drop_peopleid=m.keep_peopleid))
       OR NOT EXISTS(SELECT 1 FROM person_remap WHERE drop_peopleid=16492 AND keep_peopleid=7363) THEN
        RAISE EXCEPTION 'Reviewed person remap is invalid';
    END IF;
    IF EXISTS(SELECT 1 FROM pg_constraint WHERE contype='f' AND confrelid='public.people'::regclass
        AND conrelid NOT IN ('public.credits'::regclass,'public.people_aliases'::regclass,'public.people_external_ids'::regclass))
       OR EXISTS(SELECT 1 FROM public.merge_people m JOIN person_remap r ON m.id=r.drop_peopleid OR m.should_be_id=r.drop_peopleid) THEN
        RAISE EXCEPTION 'Unexpected person dependency; inspect before merging';
    END IF;
    -- Compute expected relation sets BEFORE changing anything; collapse only duplicate triples/pairs.
    CREATE TEMP TABLE expected_people ON COMMIT DROP AS SELECT p.* FROM public.people p
        WHERE NOT EXISTS(SELECT 1 FROM person_remap r WHERE r.drop_peopleid=p.peopleid);
    CREATE TEMP TABLE expected_credits ON COMMIT DROP AS SELECT DISTINCT c.movieid,
        coalesce(r.keep_peopleid,c.peopleid) AS peopleid,c.credited_as
        FROM public.credits c LEFT JOIN person_remap r ON r.drop_peopleid=c.peopleid;
    CREATE TEMP TABLE expected_external_ids ON COMMIT DROP AS SELECT e.source,e.external_id,
        coalesce(r.keep_peopleid,e.peopleid) AS peopleid
        FROM public.people_external_ids e LEFT JOIN person_remap r ON r.drop_peopleid=e.peopleid;
    CREATE TEMP TABLE expected_aliases ON COMMIT DROP AS
        SELECT coalesce(r.keep_peopleid,a.peopleid) AS peopleid,a.alias
        FROM public.people_aliases a LEFT JOIN person_remap r ON r.drop_peopleid=a.peopleid
        UNION SELECT keep_peopleid,drop_name FROM person_remap;
    IF (SELECT count(*) FROM expected_people)<>(v_payload#>>'{expected_after,people}')::integer
       OR (SELECT count(*) FROM expected_credits)<>(v_payload#>>'{expected_after,credits}')::integer
       OR (SELECT count(*) FROM expected_external_ids)<>(v_payload#>>'{expected_after,external_people}')::integer
       OR (SELECT count(*) FROM expected_aliases)<>(v_payload#>>'{expected_after,aliases}')::integer
       OR EXISTS(SELECT source,peopleid FROM expected_external_ids GROUP BY source,peopleid HAVING count(*)>1) THEN
        RAISE EXCEPTION 'Predicted relation counts or source uniqueness do not match preflight';
    END IF;
    CREATE SCHEMA p2_before_people_dedup20261204;
    FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('CREATE TABLE p2_before_people_dedup20261204.%I AS TABLE public.%I',v_table.tablename,v_table.tablename);
    END LOOP;
    CREATE TABLE p2_before_people_dedup20261204.person_remap AS TABLE person_remap;
    CREATE TABLE p2_before_people_dedup20261204.dedup_payload(payload jsonb NOT NULL,payload_sha256 text NOT NULL);
    INSERT INTO p2_before_people_dedup20261204.dedup_payload VALUES(v_payload,'a65201982a7c7215d518d8625ab5c374ced3e792a264427db375a86ca69b7ac1');
    v_before:=jsonb_build_object('people',(SELECT count(*) FROM public.people),'credits',(SELECT count(*) FROM public.credits),
        'aliases',(SELECT count(*) FROM public.people_aliases),'external_ids',(SELECT count(*) FROM public.people_external_ids));
    INSERT INTO public.credits(movieid,peopleid,credited_as)
        SELECT c.movieid,r.keep_peopleid,c.credited_as FROM public.credits c
        JOIN person_remap r ON r.drop_peopleid=c.peopleid ON CONFLICT DO NOTHING;
    DELETE FROM public.credits c USING person_remap r WHERE c.peopleid=r.drop_peopleid;
    INSERT INTO public.people_aliases(peopleid,alias)
        SELECT r.keep_peopleid,a.alias FROM public.people_aliases a
        JOIN person_remap r ON r.drop_peopleid=a.peopleid ON CONFLICT DO NOTHING;
    INSERT INTO public.people_aliases(peopleid,alias)
        SELECT keep_peopleid,drop_name FROM person_remap ON CONFLICT DO NOTHING;
    DELETE FROM public.people_aliases a USING person_remap r WHERE a.peopleid=r.drop_peopleid;
    UPDATE public.people_external_ids e SET peopleid=r.keep_peopleid FROM person_remap r WHERE e.peopleid=r.drop_peopleid;
    DELETE FROM public.people p USING person_remap r WHERE p.peopleid=r.drop_peopleid;
    GET DIAGNOSTICS v_deleted=ROW_COUNT;
    IF v_deleted<>195 THEN RAISE EXCEPTION 'Expected 195 duplicate person deletions, got %',v_deleted; END IF;
    -- Exact two-way set comparison proves all relationships survive under canonical person ids.
    IF EXISTS(TABLE public.people EXCEPT TABLE expected_people) OR EXISTS(TABLE expected_people EXCEPT TABLE public.people)
       OR EXISTS(TABLE public.credits EXCEPT TABLE expected_credits) OR EXISTS(TABLE expected_credits EXCEPT TABLE public.credits)
       OR EXISTS(TABLE public.people_external_ids EXCEPT TABLE expected_external_ids) OR EXISTS(TABLE expected_external_ids EXCEPT TABLE public.people_external_ids)
       OR EXISTS(TABLE public.people_aliases EXCEPT TABLE expected_aliases) OR EXISTS(TABLE expected_aliases EXCEPT TABLE public.people_aliases)
       OR EXISTS(SELECT 1 FROM public.people p JOIN person_remap r ON p.peopleid=r.drop_peopleid)
       OR EXISTS(SELECT 1 FROM public.credits c LEFT JOIN public.people p USING(peopleid) WHERE p.peopleid IS NULL)
       OR EXISTS(SELECT 1 FROM public.people_aliases a LEFT JOIN public.people p USING(peopleid) WHERE p.peopleid IS NULL)
       OR EXISTS(SELECT 1 FROM public.people_external_ids e LEFT JOIN public.people p USING(peopleid) WHERE p.peopleid IS NULL) THEN
        RAISE EXCEPTION 'Canonical person/relationship preservation check failed';
    END IF;
    FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public'
        AND tablename NOT IN ('people','credits','people_aliases','people_external_ids') LOOP
        EXECUTE format('SELECT EXISTS(TABLE public.%I EXCEPT TABLE p2_before_people_dedup20261204.%I) OR '
            ||'EXISTS(TABLE p2_before_people_dedup20261204.%I EXCEPT TABLE public.%I)',
            v_table.tablename,v_table.tablename,v_table.tablename,v_table.tablename) INTO STRICT v_raw;
        IF v_raw::boolean THEN RAISE EXCEPTION 'Unrelated table changed: %',v_table.tablename; END IF;
    END LOOP;
    IF (SELECT count(*) FROM public.movies)<>9951
       OR EXISTS(SELECT 1 FROM public.movies m WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='D'))
       OR (SELECT count(*) FROM public.movies m WHERE EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A'))<>9949 THEN
        RAISE EXCEPTION 'Movie coverage changed';
    END IF;
    v_after:=jsonb_build_object('people',(SELECT count(*) FROM public.people),'credits',(SELECT count(*) FROM public.credits),
        'aliases',(SELECT count(*) FROM public.people_aliases),'external_ids',(SELECT count(*) FROM public.people_external_ids));
    v_result:=jsonb_build_object('executed_at',clock_timestamp(),'database',current_database(),'before',v_before,'after',v_after,
        'merge_groups',190,'deleted_people',v_deleted,
        'deleted_imported_duplicates',(SELECT count(*) FROM person_remap WHERE drop_peopleid>16489),
        'deleted_original_duplicates',(SELECT count(*) FROM person_remap WHERE drop_peopleid<=16489),
        'collapsed_duplicate_credits',(v_before->>'credits')::integer-(v_after->>'credits')::integer,
        'all_canonical_relationship_sets_preserved',true,'unrelated_tables_unchanged',true,
        'charlie_kaufman_kept_id',7363,'charlie_kaufman_deleted_id',16492,
        'remaining_name_collision_cases',jsonb_array_length(v_payload->'remaining_review'),
        'backup_schema','p2_before_people_dedup20261204');
    CREATE TABLE p2_before_people_dedup20261204.dedup_verification(verification jsonb NOT NULL);
    INSERT INTO p2_before_people_dedup20261204.dedup_verification VALUES(v_result);
    RAISE NOTICE 'Person deduplication verified: %',v_result;
END
$dedup_people$;
