-- Approved default: Jina text-matching; synopsis 91%, genres 4%, directors 5%.
DO $adopt_jina_default$
DECLARE
 v_original text; v_new text; v_backup text; v_before text; v_after text;
 v_original_results jsonb; v_backup_results jsonb; v_error double precision; v_verification jsonb;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 PERFORM pg_advisory_xact_lock(20261205,915);
 LOCK TABLE p2_similarity_trial20261204.features IN SHARE MODE;
 IF to_regprocedure('p2_similarity_trial20261204.similar_movies_minilm_80_17_3(integer,integer)') IS NOT NULL THEN
   RAISE EXCEPTION 'Backup already exists; inspect the previously adopted settings';
 END IF;
 IF encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/jina_weight_search_100_20261205/training_result.json'),'UTF8')),'hex')<>'1753fe932abe9792a8106a409f7693b8b2de2562cf200380d156c78333b74d4a' THEN
   RAISE EXCEPTION 'Selected training result changed';
 END IF;
 SELECT pg_get_functiondef('p2_similarity_trial20261204.similar_movies(integer,integer)'::regprocedure) INTO STRICT v_original;
 IF position('f.embedding OPERATOR(public.<=>) t.embedding' IN v_original)=0
 OR position('0.80*synopsis_similarity+0.17*genre_similarity+0.03*director_similarity' IN v_original)=0 THEN
   RAISE EXCEPTION 'Current default differs from the expected MiniLM baseline';
 END IF;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO STRICT v_before
 FROM p2_similarity_trial20261204.features f;
 SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('target_movieid',t.movieid) ORDER BY t.movieid,r.rank_no)
 INTO STRICT v_original_results FROM (VALUES(969),(7514),(9271)) t(movieid)
 CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies(t.movieid,10) r;
 v_backup := replace(v_original,'FUNCTION p2_similarity_trial20261204.similar_movies(',
     'FUNCTION p2_similarity_trial20261204.similar_movies_minilm_80_17_3(');
 IF v_backup=v_original THEN RAISE EXCEPTION 'Could not prepare original-query backup'; END IF;
 EXECUTE v_backup;
 SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('target_movieid',t.movieid) ORDER BY t.movieid,r.rank_no)
 INTO STRICT v_backup_results FROM (VALUES(969),(7514),(9271)) t(movieid)
 CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies_minilm_80_17_3(t.movieid,10) r;
 IF v_original_results<>v_backup_results THEN RAISE EXCEPTION 'Original-query backup differs'; END IF;
 v_new := replace(v_original,'f.embedding OPERATOR(public.<=>) t.embedding',
      'f.embedding_jina OPERATOR(public.<=>) t.embedding_jina');
 v_new := replace(v_new,'0.80*synopsis_similarity+0.17*genre_similarity+0.03*director_similarity',
      '0.91*synopsis_similarity+0.04*genre_similarity+0.05*director_similarity');
 EXECUTE v_new;
 COMMENT ON FUNCTION p2_similarity_trial20261204.similar_movies(integer,integer)
   IS 'User-approved default 2026-12-05: Jina v5 nano text-matching 768d; synopsis 0.91, genres 0.04, directors 0.05. MiniLM baseline is retained as similar_movies_minilm_80_17_3.';
 CREATE TEMP TABLE adopted_results ON COMMIT DROP AS
 SELECT t.movieid AS target_movieid,r.* FROM (VALUES(969),(7514),(9271)) t(movieid)
 CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies(t.movieid,10) r;
 CREATE TEMP TABLE adopted_expected ON COMMIT DROP AS
 SELECT * FROM jsonb_to_recordset(pg_read_file('E:/chatgpt/database/project2/data/jina_weight_search_100_20261205/adoption/numpy_reference.json')::jsonb)
 AS r(target_movieid integer,rank_no integer,movieid integer,similarity double precision,
   synopsis_similarity double precision,genre_similarity double precision,director_similarity double precision);
 IF (SELECT count(*) FROM adopted_results)<>30
 OR EXISTS(SELECT target_movieid,rank_no,movieid FROM adopted_results EXCEPT SELECT target_movieid,rank_no,movieid FROM adopted_expected)
 OR EXISTS(SELECT target_movieid,rank_no,movieid FROM adopted_expected EXCEPT SELECT target_movieid,rank_no,movieid FROM adopted_results) THEN
   RAISE EXCEPTION 'Default Jina query ranking differs from independent reference';
 END IF;
 SELECT max(greatest(abs(a.similarity-e.similarity),abs(a.synopsis_similarity-e.synopsis_similarity),
     abs(a.genre_similarity-e.genre_similarity),abs(a.director_similarity-e.director_similarity)))
 INTO STRICT v_error FROM adopted_results a JOIN adopted_expected e USING(target_movieid,rank_no,movieid);
 IF v_error>0.000001 THEN RAISE EXCEPTION 'Default Jina score mismatch'; END IF;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO STRICT v_after
 FROM p2_similarity_trial20261204.features f;
 IF v_before<>v_after THEN RAISE EXCEPTION 'Stored feature/vector data changed'; END IF;
 v_verification := jsonb_build_object('database',current_database(),'adopted_at',clock_timestamp(),
   'default_function','p2_similarity_trial20261204.similar_movies',
   'model','jinaai/jina-embeddings-v5-text-nano-text-matching','dimensions',768,
   'weights',jsonb_build_object('synopsis',.91,'genres',.04,'directors',.05),
   'original_function_preserved_as','p2_similarity_trial20261204.similar_movies_minilm_80_17_3',
   'original_query_backup_verified',true,'all_feature_data_unchanged',v_before=v_after,
   'feature_fingerprint',v_after,'verified_queries',3,'verified_rows',30,'max_numpy_score_error',v_error,
   'original_function_definition',v_original,'new_function_definition',v_new);
 CREATE TEMP TABLE adoption_verification(verification jsonb) ON COMMIT DROP;
 INSERT INTO adoption_verification VALUES(v_verification);
 COPY adoption_verification TO 'E:/chatgpt/database/project2/data/jina_weight_search_100_20261205/adoption/sql_verification.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$adopt_jina_default$;
