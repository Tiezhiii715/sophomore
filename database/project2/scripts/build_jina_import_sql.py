"""Prepare an atomic, additive database import after all vectors are verified."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/jina_vectors_20261205'


def main():
    manifest_path = OUT / 'manifest.json'
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    assert manifest['movies'] == 9951 and manifest['dimensions'] == 768
    assert manifest['truncated_synopses'] == 0 and not manifest['database_imported']
    assert hashlib.sha256((OUT / 'features_jina.csv').read_bytes()).hexdigest() == manifest['features_sha256']
    comment = json.dumps({k: manifest[k] for k in ['model', 'revision', 'dimensions', 'prompt',
        'normalization', 'pooling', 'weights_sha256']}, ensure_ascii=False).replace("'", "''")
    sql = r"""-- Add Jina vectors without changing the MiniLM vector column or query function.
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
 v_manifest := pg_read_file('__MANIFEST_PATH__')::jsonb;
 IF encode(sha256(convert_to(pg_read_file('__FEATURES_PATH__'),'UTF8')),'hex') <> '__FEATURES_SHA__'
 OR encode(sha256(convert_to(pg_read_file('__SNAPSHOT_PATH__'),'UTF8')),'hex') <> '__SNAPSHOT_SHA__'
 OR v_manifest->>'features_sha256' <> '__FEATURES_SHA__'
 OR (v_manifest->>'movies')::integer <> 9951 OR (v_manifest->>'dimensions')::integer <> 768 THEN
   RAISE EXCEPTION 'Source file checksum or manifest mismatch';
 END IF;
 CREATE TEMP TABLE jina_source_snapshot(snapshot jsonb) ON COMMIT DROP;
 COPY jina_source_snapshot FROM '__SNAPSHOT_PATH__' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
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
 COPY jina_vector_stage FROM '__FEATURES_PATH__' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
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
 COMMENT ON COLUMN p2_similarity_trial20261204.features.embedding_jina IS '__COMMENT__';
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
 COPY jina_import_verification TO '__VERIFICATION_PATH__' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 RAISE NOTICE 'Jina import verified: 9951 new vectors; all 9951 old vectors preserved.';
END
$install_jina_vectors$;
"""
    substitutions = {
        'MANIFEST_PATH': manifest_path.as_posix(), 'FEATURES_PATH': (OUT / 'features_jina.csv').as_posix(),
        'SNAPSHOT_PATH': (OUT / 'source_snapshot.csv').as_posix(),
        'VERIFICATION_PATH': (OUT / 'sql_verification.csv').as_posix(),
        'FEATURES_SHA': manifest['features_sha256'], 'SNAPSHOT_SHA': manifest['snapshot_sha256'],
        'COMMENT': comment,
    }
    for key, value in substitutions.items():
        sql = sql.replace(f'__{key}__', value)
    assert '__' not in sql
    (ROOT / 'sql/35_import_jina_vectors.sql').write_text(sql, encoding='utf-8')
    (ROOT / 'sql/36_show_both_embedding_models.sql').write_text("""-- Inspect both retained embedding models.
SELECT count(*) AS movies,
       count(embedding) AS original_384d_vectors,
       count(embedding_jina) AS jina_768d_vectors,
       min(public.vector_dims(embedding)) AS original_dimensions,
       min(public.vector_dims(embedding_jina)) AS jina_dimensions
FROM p2_similarity_trial20261204.features;
""", encoding='utf-8')
    print('Prepared additive import and verification SQL.')


if __name__ == '__main__':
    main()
