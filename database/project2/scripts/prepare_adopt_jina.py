"""Prepare the approved default query change, preserving the original query."""
import csv
import hashlib
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/jina_weight_search_100_20261205/adoption'
OUT.mkdir(exist_ok=True)
csv.field_size_limit(100_000_000)
with (ROOT / 'data/jina_vectors_20261205/source_snapshot.csv').open(encoding='utf-8', newline='') as stream:
    movies = json.loads(next(csv.DictReader(stream))['snapshot'])['movies']
ids = np.array([m['movieid'] for m in movies])
index = {int(mid): i for i, mid in enumerate(ids)}
vectors = np.load(ROOT / 'data/jina_vectors_20261205/synopsis_vectors_jina.npy', allow_pickle=False).astype(np.float64)
vectors /= np.linalg.norm(vectors, axis=1)[:, None]
genres = np.zeros((len(ids), 19))
directors = [set(d['peopleid'] for d in m['directors']) for m in movies]
for i, movie in enumerate(movies):
    genres[i, np.array(movie['genreids']) - 1] = 1
genres /= np.linalg.norm(genres, axis=1)[:, None]
references = []
for target in [969, 7514, 9271]:
    i = index[target]
    p = vectors @ vectors[i]
    g = genres @ genres[i]
    d = np.array([len(ds & directors[i]) / np.sqrt(len(ds) * len(directors[i])) for ds in directors])
    total = .91 * p + .04 * g + .05 * d
    total[i] = -np.inf
    order = np.lexsort((ids, -p, -total))[:10]
    for rank, j in enumerate(order, 1):
        references.append({'target_movieid': target, 'rank_no': rank, 'movieid': int(ids[j]),
            'similarity': float(total[j]), 'synopsis_similarity': float(p[j]),
            'genre_similarity': float(g[j]), 'director_similarity': float(d[j])})
(OUT / 'numpy_reference.json').write_text(json.dumps(references, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
training_path = ROOT / 'data/jina_weight_search_100_20261205/training_result.json'
training = json.loads(training_path.read_text(encoding='utf-8'))
assert training['selected']['weights'] == {'synopsis': .91, 'genres': .04, 'directors': .05}
sql = r"""-- Approved default: Jina text-matching; synopsis 91%, genres 4%, directors 5%.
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
 IF encode(sha256(convert_to(pg_read_file('__TRAINING__'),'UTF8')),'hex')<>'__TRAINING_SHA__' THEN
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
 SELECT * FROM jsonb_to_recordset(pg_read_file('__REFERENCE__')::jsonb)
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
 COPY adoption_verification TO '__VERIFICATION__' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$adopt_jina_default$;
"""
for key, value in {'TRAINING':training_path.as_posix(),'TRAINING_SHA':hashlib.sha256(training_path.read_bytes()).hexdigest(),
    'REFERENCE':(OUT/'numpy_reference.json').as_posix(),'VERIFICATION':(OUT/'sql_verification.csv').as_posix()}.items():
    sql=sql.replace(f'__{key}__',value)
assert '__' not in sql
(ROOT/'sql/38_adopt_jina_default.sql').write_text(sql,encoding='utf-8')
(ROOT/'sql/39_query_similar_movies.sql').write_text("""-- Default: Jina, synopsis 91%, genres 4%, directors 5%.
-- Replace 969 with the target movieid.
SELECT * FROM p2_similarity_trial20261204.similar_movies(969,10);
-- Original MiniLM 80/17/3 remains available as:
-- SELECT * FROM p2_similarity_trial20261204.similar_movies_minilm_80_17_3(969,10);
""",encoding='utf-8')
print('Prepared approved default switch and 3 independent verification queries.')
