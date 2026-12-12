"""Generate a read-only full-catalog comparison for both stored embedding columns."""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/model_comparison_100_20261205'
TRAIN = ROOT / 'data/weight_search_100_20261205'
sql = r"""-- Same original 100 queries, same frozen 73/18/9 weights, both stored models.
DO $compare_models_100$
DECLARE
 v_config jsonb; v_judgments jsonb; v_table record; v_hash text;
 v_before jsonb := '{}'::jsonb; v_after jsonb := '{}'::jsonb;
 v_features_before text; v_features_after text; v_metadata jsonb;
BEGIN
 IF current_database() <> 'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 IF encode(sha256(convert_to(pg_read_file('__CONFIG__'),'UTF8')),'hex') <> '__CONFIG_SHA__'
 OR encode(sha256(convert_to(pg_read_file('__LABELS__'),'UTF8')),'hex') <> '__LABELS_SHA__'
 OR encode(sha256(convert_to(pg_read_file('__TRAINING__'),'UTF8')),'hex') <> '__TRAINING_SHA__' THEN
   RAISE EXCEPTION 'Frozen query list, labels, or weights changed';
 END IF;
 v_config := pg_read_file('__CONFIG__')::jsonb;
 v_judgments := pg_read_file('__LABELS__')::jsonb->'judgments';
 LOCK TABLE p2_similarity_trial20261204.features IN SHARE MODE;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('LOCK TABLE public.%I IN SHARE MODE',v_table.tablename);
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_before := v_before || jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO STRICT v_features_before
 FROM p2_similarity_trial20261204.features f;
 IF (SELECT count(*) FROM public.movies) <> 9951
 OR (SELECT count(embedding) FROM p2_similarity_trial20261204.features) <> 9951
 OR (SELECT count(embedding_jina) FROM p2_similarity_trial20261204.features) <> 9951
 OR EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features f JOIN public.movies m USING(movieid)
    WHERE f.synopsis_sha256 <> encode(sha256(convert_to(m.description,'UTF8')),'hex')
       OR f.genreids <> ARRAY(SELECT genreid FROM public.movie_genres g WHERE g.movieid=f.movieid ORDER BY genreid)
       OR f.directorids <> ARRAY(SELECT peopleid FROM public.credits c WHERE c.movieid=f.movieid AND c.credited_as='D' ORDER BY peopleid)) THEN
   RAISE EXCEPTION 'Stored features are missing or out of date';
 END IF;
 CREATE TEMP TABLE comparison_targets(query_no integer PRIMARY KEY,movieid integer UNIQUE NOT NULL) ON COMMIT DROP;
 INSERT INTO comparison_targets SELECT ordinality::integer,value::integer
 FROM jsonb_array_elements_text(v_config->'training_queries') WITH ORDINALITY;
 IF (SELECT count(*) FROM comparison_targets) <> 100 THEN RAISE EXCEPTION 'Expected original 100 targets'; END IF;
 CREATE TEMP TABLE comparison_models(model text PRIMARY KEY) ON COMMIT DROP;
 INSERT INTO comparison_models VALUES('minilm'),('jina');
 CREATE TEMP TABLE comparison_top10 ON COMMIT DROP AS
 SELECT t.query_no,t.movieid AS target_movieid,model.model,r.*
 FROM comparison_targets t JOIN p2_similarity_trial20261204.features q USING(movieid)
 CROSS JOIN comparison_models model
 CROSS JOIN LATERAL (
   SELECT row_number() OVER(ORDER BY chosen.similarity DESC,chosen.synopsis_similarity DESC,chosen.movieid ASC)::integer AS rank_no,chosen.*
   FROM (
     SELECT c.*,.73*c.synopsis_similarity+.18*c.genre_similarity+.09*c.director_similarity AS similarity
     FROM (
       SELECT f.movieid,
         greatest(-1.0,least(1.0,CASE WHEN model.model='minilm'
           THEN 1.0-(f.embedding OPERATOR(public.<=>) q.embedding)
           ELSE 1.0-(f.embedding_jina OPERATOR(public.<=>) q.embedding_jina) END)) AS synopsis_similarity,
         (SELECT count(*) FROM unnest(f.genreids) g(id) WHERE g.id=ANY(q.genreids))::double precision
           /sqrt(cardinality(f.genreids)::double precision*cardinality(q.genreids)) AS genre_similarity,
         (SELECT count(*) FROM unnest(f.directorids) d(id) WHERE d.id=ANY(q.directorids))::double precision
           /sqrt(cardinality(f.directorids)::double precision*cardinality(q.directorids)) AS director_similarity
       FROM p2_similarity_trial20261204.features f WHERE f.movieid<>t.movieid
     ) c
     ORDER BY similarity DESC,c.synopsis_similarity DESC,c.movieid ASC LIMIT 10
   ) chosen
 ) r;
 IF (SELECT count(*) FROM comparison_top10) <> 2000
 OR EXISTS(SELECT 1 FROM comparison_top10 WHERE movieid=target_movieid)
 OR EXISTS(SELECT 1 FROM comparison_top10 GROUP BY model,target_movieid HAVING count(*)<>10 OR count(DISTINCT movieid)<>10) THEN
   RAISE EXCEPTION 'Incorrect top-ten coverage';
 END IF;
 CREATE TEMP TABLE comparison_judged ON COMMIT DROP AS
 SELECT model.model,t.movieid AS target_movieid,f.movieid,
   greatest(-1.0,least(1.0,CASE WHEN model.model='minilm'
     THEN 1.0-(f.embedding OPERATOR(public.<=>) q.embedding)
     ELSE 1.0-(f.embedding_jina OPERATOR(public.<=>) q.embedding_jina) END)) AS synopsis_similarity,
   (SELECT count(*) FROM unnest(f.genreids) g(id) WHERE g.id=ANY(q.genreids))::double precision
     /sqrt(cardinality(f.genreids)::double precision*cardinality(q.genreids)) AS genre_similarity,
   (SELECT count(*) FROM unnest(f.directorids) d(id) WHERE d.id=ANY(q.directorids))::double precision
     /sqrt(cardinality(f.directorids)::double precision*cardinality(q.directorids)) AS director_similarity
 FROM comparison_targets t JOIN p2_similarity_trial20261204.features q USING(movieid)
 CROSS JOIN comparison_models model
 CROSS JOIN LATERAL jsonb_array_elements(v_judgments->t.movieid::text) label
 JOIN p2_similarity_trial20261204.features f ON f.movieid=(label.value->>0)::integer;
 IF (SELECT count(*) FROM comparison_judged)<>1200 THEN RAISE EXCEPTION 'Expected 600 pairs for each model'; END IF;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO STRICT v_features_after
 FROM p2_similarity_trial20261204.features f;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_after := v_after || jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 IF v_before<>v_after OR v_features_before<>v_features_after THEN RAISE EXCEPTION 'Source or vector data changed'; END IF;
 v_metadata := jsonb_build_object('database',current_database(),'queried_at',clock_timestamp(),
   'queries',100,'catalog_movies',9951,'candidates_per_query',9950,'ranked_rows',2000,
   'judged_score_rows',1200,'weights',jsonb_build_object('synopsis',.73,'genres',.18,'directors',.09),
   'frozen_labels_sha256','__LABELS_SHA__','frozen_config_sha256','__CONFIG_SHA__',
   'actual_postgresql_query',true,'weights_retuned',false,'source_tables_unchanged',true,
   'feature_table_unchanged',true,'feature_table_fingerprint',v_features_after,
   'public_table_fingerprints',v_after);
 CREATE TEMP TABLE comparison_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO comparison_export SELECT jsonb_build_object('metadata',v_metadata,
   'top10',(SELECT jsonb_agg(to_jsonb(r) ORDER BY query_no,model,rank_no) FROM comparison_top10 r),
   'judged_scores',(SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('similarity',.73*synopsis_similarity+.18*genre_similarity+.09*director_similarity)
        ORDER BY target_movieid,model,movieid) FROM comparison_judged r));
 COPY comparison_export TO '__EXPORT__' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 RAISE NOTICE 'Both models compared: 100 targets, 2000 top-ten results, 1200 fixed-pair scores; no stored data changed.';
END
$compare_models_100$;
"""
paths = {'CONFIG': TRAIN / 'frozen_config.json', 'LABELS': TRAIN / 'frozen_judgments.json',
         'TRAINING': TRAIN / 'training_result.json', 'EXPORT': OUT / 'sql_export.csv'}
for key, path in paths.items():
    sql = sql.replace(f'__{key}__', path.as_posix())
    if path.exists() and key != 'EXPORT':
        sql = sql.replace(f'__{key}_SHA__', hashlib.sha256(path.read_bytes()).hexdigest())
assert '__' not in sql
(ROOT / 'sql/37_compare_embedding_models_100.sql').write_text(sql, encoding='utf-8')
print('Prepared sql/37_compare_embedding_models_100.sql')
