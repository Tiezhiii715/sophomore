-- Add Jina vectors without changing the MiniLM vector column or query function.
DO $install_jina_vectors$
DECLARE
 v_snapshot jsonb; v_manifest jsonb; v_table record; v_hash text;
 v_public_before jsonb := '{}'::jsonb; v_public_after jsonb := '{}'::jsonb;
 v_old_before text; v_old_after text; v_old_features text; v_verification jsonb;
 v_updated integer; v_norm_error double precision; v_old_results jsonb; v_old_results_after jsonb;
BEGIN
 IF current_database() <> 'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 PERFORM pg_advisory_xact_lock(20261205, 768);
 LOCK TABLE p2_similarity_trial20261204.features IN ACCESS EXCLUSIVE MODE;
 IF EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='p2_similarity_trial20261204'
     AND table_name='features' AND column_name='embedding_jina') THEN
   RAISE EXCEPTION 'Jina column already exists; inspect the existing import first';
 END IF;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('LOCK TABLE public.%I IN SHARE MODE',v_table.tablename);
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_public_before := v_public_before || jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 v_manifest := pg_read_file('E:/chatgpt/database/project2/data/jina_vectors_20261205/manifest.json')::jsonb;
 IF encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/jina_vectors_20261205/features_jina.csv'),'UTF8')),'hex') <> '76ee3bce2250047a7473b5f6a5228882d2de504e5d64b3d837f2463a2f900add'
 OR encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/jina_vectors_20261205/source_snapshot.csv'),'UTF8')),'hex') <> 'efc39e93db03be827aa456d1367ab5d8bb628d6c736b960f869b22c36e49154b'
 OR v_manifest->>'features_sha256' <> '76ee3bce2250047a7473b5f6a5228882d2de504e5d64b3d837f2463a2f900add'
 OR (v_manifest->>'movies')::integer <> 9951 OR (v_manifest->>'dimensions')::integer <> 768 THEN
   RAISE EXCEPTION 'Source file checksum or manifest mismatch';
 END IF;
 CREATE TEMP TABLE jina_source_snapshot(snapshot jsonb) ON COMMIT DROP;
 COPY jina_source_snapshot FROM 'E:/chatgpt/database/project2/data/jina_vectors_20261205/source_snapshot.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
 SELECT snapshot INTO STRICT v_snapshot FROM jina_source_snapshot;
 IF v_snapshot->>'database' <> 'project2' OR (SELECT count(*) FROM public.movies) <> 9951
 OR EXISTS(TABLE public.movies EXCEPT SELECT * FROM jsonb_populate_recordset(NULL::public.movies,v_snapshot->'movies'))
 OR EXISTS(SELECT * FROM jsonb_populate_recordset(NULL::public.movies,v_snapshot->'movies') EXCEPT TABLE public.movies) THEN
   RAISE EXCEPTION 'Movie source data changed since encoding';
 END IF;
 SELECT md5(string_agg(movieid::text||':'||embedding::text,E'\n' ORDER BY movieid)),
        md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid))
 INTO STRICT v_old_before,v_old_features FROM p2_similarity_trial20261204.features f;
 IF v_old_before <> v_snapshot->>'old_embedding_fingerprint'
 OR v_old_features <> v_snapshot->>'old_feature_fingerprint'
 OR (SELECT count(*) FROM p2_similarity_trial20261204.features) <> 9951 THEN
   RAISE EXCEPTION 'Original vectors or features changed since snapshot';
 END IF;
 SELECT jsonb_agg(to_jsonb(r) ORDER BY rank_no) INTO STRICT v_old_results
 FROM p2_similarity_trial20261204.similar_movies(9271,10) r;
 IF jsonb_array_length(v_old_results) <> 10 THEN RAISE EXCEPTION 'Original query failed'; END IF;
 CREATE TEMP TABLE jina_vector_stage(
   movieid integer PRIMARY KEY, synopsis_sha256 text NOT NULL,
   embedding_jina public.vector(768) NOT NULL
 ) ON COMMIT DROP;
 COPY jina_vector_stage FROM 'E:/chatgpt/database/project2/data/jina_vectors_20261205/features_jina.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
 IF (SELECT count(*) FROM jina_vector_stage) <> 9951
 OR EXISTS(SELECT 1 FROM jina_vector_stage s LEFT JOIN public.movies m USING(movieid)
     LEFT JOIN p2_similarity_trial20261204.features f USING(movieid)
     WHERE m.movieid IS NULL OR f.movieid IS NULL
       OR s.synopsis_sha256 <> encode(sha256(convert_to(m.description,'UTF8')),'hex')
       OR s.synopsis_sha256 <> f.synopsis_sha256
       OR abs(1+(s.embedding_jina OPERATOR(public.<#>) s.embedding_jina)) > 0.00001)
 OR EXISTS(SELECT 1 FROM public.movies m LEFT JOIN jina_vector_stage s USING(movieid) WHERE s.movieid IS NULL) THEN
   RAISE EXCEPTION 'New vector coverage, synopsis identity, or normalization check failed';
 END IF;
 ALTER TABLE p2_similarity_trial20261204.features ADD COLUMN embedding_jina public.vector(768);
 UPDATE p2_similarity_trial20261204.features f SET embedding_jina=s.embedding_jina
 FROM jina_vector_stage s WHERE s.movieid=f.movieid;
 GET DIAGNOSTICS v_updated = ROW_COUNT;
 IF v_updated <> 9951 THEN RAISE EXCEPTION 'Wrong number of updated rows'; END IF;
 ALTER TABLE p2_similarity_trial20261204.features ALTER COLUMN embedding_jina SET NOT NULL;
 COMMENT ON COLUMN p2_similarity_trial20261204.features.embedding_jina IS '{"model": "jinaai/jina-embeddings-v5-text-nano-text-matching", "revision": "a75863a1a1ada69eda80f20ae26b5f40b4a823bc", "dimensions": 768, "prompt": "Document: ", "normalization": "L2", "pooling": "last-token", "weights_sha256": "5963f7a6e0218b82737b77b3157ec459383088c0e089e958b6a09b2dd802f1dc"}';
 IF EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features f JOIN jina_vector_stage s USING(movieid)
    WHERE f.embedding_jina::text <> s.embedding_jina::text)
 OR EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features WHERE public.vector_dims(embedding_jina) <> 768) THEN
   RAISE EXCEPTION 'Stored vectors differ from verified import';
 END IF;
 SELECT md5(string_agg(movieid::text||':'||embedding::text,E'\n' ORDER BY movieid)),
        md5(string_agg((to_jsonb(f)-'embedding_jina')::text,E'\n' ORDER BY movieid)),
        max(abs(1+(embedding_jina OPERATOR(public.<#>) embedding_jina)))
 INTO STRICT v_old_after,v_hash,v_norm_error FROM p2_similarity_trial20261204.features f;
 IF v_old_before <> v_old_after OR v_hash <> v_old_features THEN
   RAISE EXCEPTION 'Original vector or feature values changed';
 END IF;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_public_after := v_public_after || jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 IF v_public_before <> v_public_after THEN RAISE EXCEPTION 'Public table data changed'; END IF;
 SELECT jsonb_agg(to_jsonb(r) ORDER BY rank_no) INTO STRICT v_old_results_after
 FROM p2_similarity_trial20261204.similar_movies(9271,10) r;
 IF v_old_results_after <> v_old_results THEN RAISE EXCEPTION 'Original query results changed'; END IF;
 v_verification := jsonb_build_object('database',current_database(),'verified_at',clock_timestamp(),
   'new_vector_count',(SELECT count(embedding_jina) FROM p2_similarity_trial20261204.features),
   'old_vector_count',(SELECT count(embedding) FROM p2_similarity_trial20261204.features),
   'new_dimensions',768,'old_dimensions',384,'stored_vectors_match_import',true,
   'old_vectors_unchanged',v_old_before=v_old_after,'old_features_unchanged',true,
   'original_query_results_unchanged',v_old_results_after=v_old_results,
   'old_embedding_fingerprint',v_old_after,'new_max_squared_norm_error',v_norm_error,
   'public_tables_unchanged',v_public_before=v_public_after,
   'public_table_fingerprints',v_public_after,'model',v_manifest->>'model',
   'model_revision',v_manifest->>'revision','features_sha256',v_manifest->>'features_sha256');
 CREATE TEMP TABLE jina_import_verification(verification jsonb) ON COMMIT DROP;
 INSERT INTO jina_import_verification VALUES(v_verification);
 COPY jina_import_verification TO 'E:/chatgpt/database/project2/data/jina_vectors_20261205/sql_verification.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 RAISE NOTICE 'Jina import verified: 9951 new vectors; all 9951 old vectors preserved.';
END
$install_jina_vectors$;
