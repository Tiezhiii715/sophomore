-- Isolated, reproducible Task 2 trial; all original public tables are read-only.
DO $install_similarity_trial$
DECLARE
 v_snapshot jsonb; v_manifest jsonb; v_table record; v_hash text;
 v_public_before jsonb:='{}'::jsonb; v_public_after jsonb:='{}'::jsonb;
 v_max_error double precision; v_verification jsonb;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 PERFORM pg_advisory_xact_lock(20261204,4);
 IF to_regnamespace('p2_similarity_trial20261204') IS NOT NULL THEN
   RAISE EXCEPTION 'Trial already installed; inspect existing results rather than rerunning';
 END IF;
 IF encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/similarity_trial_snapshot_20261204.csv'),'UTF8')),'hex')<>'07a3702caa364a444a8291eaecee0dc87bd0c8e4a3eaed731f1488ebfeb52b3e'
 OR encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/similarity_trial_20261204/features.csv'),'UTF8')),'hex')<>'a2cc4f1a6d5b175fd88cd603ecd695930ba0127623fca38bf107c00900c79f4c' THEN
   RAISE EXCEPTION 'Snapshot/features checksum mismatch';
 END IF;
 v_manifest:=pg_read_file('E:/chatgpt/database/project2/data/similarity_trial_20261204/manifest.json')::jsonb;
 IF v_manifest->>'features_sha256'<>'a2cc4f1a6d5b175fd88cd603ecd695930ba0127623fca38bf107c00900c79f4c'
    OR v_manifest->>'snapshot_sha256'<>'07a3702caa364a444a8291eaecee0dc87bd0c8e4a3eaed731f1488ebfeb52b3e'
    OR v_manifest->'weights'<>'{"synopsis":0.8,"genres":0.17,"directors":0.03}'::jsonb THEN
   RAISE EXCEPTION 'Trial manifest differs from agreed settings';
 END IF;
 CREATE TEMP TABLE trial_snapshot(snapshot jsonb) ON COMMIT DROP;
 COPY trial_snapshot FROM 'E:/chatgpt/database/project2/data/similarity_trial_snapshot_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 SELECT snapshot INTO STRICT v_snapshot FROM trial_snapshot;
 IF v_snapshot->>'database'<>'project2'
 OR EXISTS(TABLE public.movies EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.movies,v_snapshot->'movies'))
 OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.movies,v_snapshot->'movies') EXCEPT TABLE public.movies) THEN
   RAISE EXCEPTION 'Movies changed since vector generation';
 END IF;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('LOCK TABLE public.%I IN SHARE MODE',v_table.tablename);
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_public_before:=v_public_before||jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public;
 IF NOT EXISTS(SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace WHERE e.extname='vector' AND n.nspname='public') THEN
   RAISE EXCEPTION 'Expected pgvector in public';
 END IF;
 CREATE SCHEMA p2_similarity_trial20261204;
 CREATE TABLE p2_similarity_trial20261204.features(
   movieid integer PRIMARY KEY,
   synopsis_sha256 text NOT NULL,
   embedding public.vector(384) NOT NULL,
   genreids integer[] NOT NULL CHECK(cardinality(genreids)>0),
   directorids integer[] NOT NULL CHECK(cardinality(directorids)>0)
 );
 COPY p2_similarity_trial20261204.features FROM 'E:/chatgpt/database/project2/data/similarity_trial_20261204/features.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 IF (SELECT count(*) FROM p2_similarity_trial20261204.features)<>9951
 OR EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features f LEFT JOIN public.movies m USING(movieid)
   WHERE m.movieid IS NULL OR f.synopsis_sha256<>encode(sha256(convert_to(m.description,'UTF8')),'hex')
   OR abs(1+(f.embedding OPERATOR(public.<#>) f.embedding))>0.00001
   OR f.genreids<>ARRAY(SELECT genreid FROM public.movie_genres mg WHERE mg.movieid=f.movieid ORDER BY genreid)
   OR f.directorids<>ARRAY(SELECT peopleid FROM public.credits c WHERE c.movieid=f.movieid AND c.credited_as='D' ORDER BY peopleid))
 OR EXISTS(SELECT 1 FROM public.movies m LEFT JOIN p2_similarity_trial20261204.features f USING(movieid) WHERE f.movieid IS NULL) THEN
   RAISE EXCEPTION 'Vector, description, genre, or director coverage check failed';
 END IF;
 CREATE TABLE p2_similarity_trial20261204.manifest(settings jsonb NOT NULL);
 INSERT INTO p2_similarity_trial20261204.manifest VALUES(v_manifest);
 EXECUTE $function$
 CREATE FUNCTION p2_similarity_trial20261204.similar_movies(p_target integer,p_limit integer DEFAULT 10)
 RETURNS TABLE(rank_no integer,movieid integer,title text,year_released integer,
   synopsis_similarity double precision,genre_similarity double precision,director_similarity double precision,
   similarity double precision,common_genres text[],common_directors text[],synopsis_rank integer)
 LANGUAGE sql STABLE SET search_path=pg_catalog,public,p2_similarity_trial20261204 AS $body$
 WITH target AS (
   SELECT * FROM p2_similarity_trial20261204.features WHERE movieid=p_target
 ), components AS (
   SELECT f.movieid,m.title::text,m.year_released,
     greatest(-1.0,least(1.0,1.0-(f.embedding OPERATOR(public.<=>) t.embedding))) AS synopsis_similarity,
     (SELECT count(*) FROM unnest(f.genreids) AS g(id) WHERE g.id=ANY(t.genreids))::double precision
       /sqrt(cardinality(f.genreids)::double precision*cardinality(t.genreids)) AS genre_similarity,
     (SELECT count(*) FROM unnest(f.directorids) AS d(id) WHERE d.id=ANY(t.directorids))::double precision
       /sqrt(cardinality(f.directorids)::double precision*cardinality(t.directorids)) AS director_similarity,
     ARRAY(SELECT genre_name FROM public.genres g WHERE g.genreid=ANY(f.genreids) AND g.genreid=ANY(t.genreids) ORDER BY genreid) AS common_genres,
     ARRAY(SELECT display_name FROM public.people p WHERE p.peopleid=ANY(f.directorids) AND p.peopleid=ANY(t.directorids) ORDER BY peopleid) AS common_directors
   FROM p2_similarity_trial20261204.features f CROSS JOIN target t JOIN public.movies m ON m.movieid=f.movieid
   WHERE f.movieid<>p_target
 ), scored AS (
   SELECT *,0.80*synopsis_similarity+0.17*genre_similarity+0.03*director_similarity AS similarity,
     row_number() OVER(ORDER BY synopsis_similarity DESC,movieid ASC)::integer AS synopsis_rank
   FROM components
 )
 SELECT row_number() OVER(ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC)::integer AS rank_no,
   movieid,title,year_released,synopsis_similarity,genre_similarity,director_similarity,
   similarity,common_genres,common_directors,synopsis_rank
 FROM scored ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC LIMIT greatest(p_limit,0)
 $body$
 $function$;
 CREATE TABLE p2_similarity_trial20261204.results AS
   SELECT target.movieid AS target_movieid,m.title AS target_title,r.*
   FROM (VALUES(969),(1037),(10191),(10414),(7514),(10642)) AS target(movieid)
   JOIN public.movies m ON m.movieid=target.movieid
   CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies(target.movieid,10) r;
 ALTER TABLE p2_similarity_trial20261204.results ADD PRIMARY KEY(target_movieid,rank_no);
 ALTER TABLE p2_similarity_trial20261204.results ADD UNIQUE(target_movieid,movieid);
 CREATE TEMP TABLE expected_trial_results ON COMMIT DROP AS
   SELECT * FROM jsonb_to_recordset(pg_read_file('E:/chatgpt/database/project2/data/similarity_trial_20261204/numpy_reference.json')::jsonb)
   AS r(target_movieid integer,movieid integer,rank integer,total_score double precision,
     synopsis_score double precision,genre_score double precision,director_score double precision,synopsis_rank integer);
 SELECT max(greatest(abs(r.similarity-e.total_score),abs(r.synopsis_similarity-e.synopsis_score),
   abs(r.genre_similarity-e.genre_score),abs(r.director_similarity-e.director_score))) INTO v_max_error
 FROM p2_similarity_trial20261204.results r JOIN expected_trial_results e USING(target_movieid,movieid);
 IF (SELECT count(*) FROM p2_similarity_trial20261204.results)<>60
 OR (SELECT count(*) FROM expected_trial_results)<>60
 OR v_max_error IS NULL OR v_max_error>0.000001
 OR EXISTS(SELECT 1 FROM expected_trial_results e LEFT JOIN p2_similarity_trial20261204.results r USING(target_movieid,movieid)
    WHERE r.movieid IS NULL OR r.rank_no<>e.rank OR r.synopsis_rank<>e.synopsis_rank)
 OR EXISTS(SELECT 1 FROM p2_similarity_trial20261204.results WHERE movieid=target_movieid OR similarity IS NULL
    OR similarity < -0.800001 OR similarity > 1.000001)
 OR EXISTS(SELECT 1 FROM p2_similarity_trial20261204.similar_movies(-1,10)) THEN
   RAISE EXCEPTION 'SQL rankings do not match independent NumPy reference: max error %',v_max_error;
 END IF;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_public_after:=v_public_after||jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 IF v_public_after<>v_public_before THEN RAISE EXCEPTION 'Original public data changed'; END IF;
 v_verification:=jsonb_build_object('database',current_database(),'checked_at',clock_timestamp(),
   'trial_schema','p2_similarity_trial20261204','movies_with_vectors',9951,'dimensions',384,'genre_dimensions',19,
   'weights',v_manifest->'weights','queries',6,'ranked_rows',60,'self_movies_excluded',true,
   'distinct_results_per_target',true,'sql_numpy_rankings_match',true,'max_sql_numpy_score_error',v_max_error,
   'public_tables_unchanged',true,'public_table_fingerprints',v_public_after,
   'pgvector_version',(SELECT extversion FROM pg_extension WHERE extname='vector'),
   'model_revision',v_manifest->'model_revision','snapshot_sha256',v_manifest->'snapshot_sha256',
   'features_sha256',v_manifest->'features_sha256','truncated_synopses',v_manifest->'truncated_synopses');
 CREATE TABLE p2_similarity_trial20261204.verification(verification jsonb NOT NULL);
 INSERT INTO p2_similarity_trial20261204.verification VALUES(v_verification);
 COPY (SELECT * FROM p2_similarity_trial20261204.results ORDER BY target_movieid,rank_no)
   TO 'E:/chatgpt/database/project2/data/similarity_trial_20261204/sql_results.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 COPY (SELECT * FROM p2_similarity_trial20261204.verification)
   TO 'E:/chatgpt/database/project2/data/similarity_trial_20261204/sql_verification.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 RAISE NOTICE 'Similarity trial verified: %',v_verification-'public_table_fingerprints';
END
$install_similarity_trial$;
