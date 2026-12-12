-- Exclude Drama from both the intersection and vector lengths at query time.
-- Leave source genres, user feedback, and stored embedding vectors intact.
DO $exclude_drama$
DECLARE v_main text;v_aspect text;v_newmain text;v_newaspect text;v_oldexpr text;
 v_featurehash text;v_feedbackhash text;v_aspecthash text;v_genrehash text;v_expected jsonb;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.genres WHERE genreid=7 AND genre_name='Drama') THEN RAISE EXCEPTION 'Drama identifier differs'; END IF;
 IF to_regprocedure('p2_similarity_trial20261204.genre_cosine_without_drama(integer[],integer[])') IS NOT NULL THEN RAISE EXCEPTION 'Already applied; inspect before rerunning'; END IF;
 PERFORM pg_advisory_xact_lock(20261206,1907);
 SELECT pg_get_functiondef('p2_similarity_trial20261204.similar_movies(integer,integer)'::regprocedure) INTO v_main;
 SELECT pg_get_functiondef('p2_similarity_trial20261204.aspect_neighbors(integer,integer,integer,integer)'::regprocedure) INTO v_aspect;
 -- Existing definitions were originally installed with Windows CRLF endings.
 v_main:=replace(v_main,chr(13),'');v_aspect:=replace(v_aspect,chr(13),'');
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO v_featurehash FROM p2_similarity_trial20261204.features f;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_feedbackhash FROM public.movie_feedback f;
 SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_aspecthash FROM public.movie_feedback_aspects a;
 SELECT md5(string_agg(to_jsonb(g)::text,E'\n' ORDER BY movieid,genreid)) INTO v_genrehash FROM public.movie_genres g;
 EXECUTE $ddl$
 CREATE FUNCTION p2_similarity_trial20261204.genre_cosine_without_drama(a integer[],b integer[])
 RETURNS double precision LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $body$
 WITH clean AS (SELECT array_remove(a,7) AS aa,array_remove(b,7) AS bb)
 SELECT coalesce((SELECT count(*) FROM unnest(aa) g WHERE g=ANY(bb))::double precision
   /nullif(sqrt(cardinality(aa)::double precision*cardinality(bb)),0),0::double precision) FROM clean
 $body$;
 $ddl$;
 v_oldexpr:=E'(SELECT count(*) FROM unnest(f.genreids) AS g(id) WHERE g.id=ANY(t.genreids))::double precision\n       /sqrt(cardinality(f.genreids)::double precision*cardinality(t.genreids)) AS genre_similarity';
 IF position(v_oldexpr IN v_main)=0 THEN RAISE EXCEPTION 'Unexpected overall genre expression'; END IF;
 v_newmain:=replace(v_main,v_oldexpr,'p2_similarity_trial20261204.genre_cosine_without_drama(f.genreids,t.genreids) AS genre_similarity');
 v_newmain:=replace(v_newmain,'WHERE g.genreid=ANY(f.genreids) AND g.genreid=ANY(t.genreids)','WHERE g.genreid<>7 AND g.genreid=ANY(f.genreids) AND g.genreid=ANY(t.genreids)');
 v_oldexpr:=E'(SELECT count(*) FROM unnest(f.genreids) g WHERE g=ANY(t.genreids))::double precision\n                        /nullif(sqrt(cardinality(f.genreids)::double precision*cardinality(t.genreids)),0) AS sim';
 IF position(v_oldexpr IN v_aspect)=0 THEN RAISE EXCEPTION 'Unexpected aspect genre expression'; END IF;
 v_newaspect:=replace(v_aspect,v_oldexpr,'p2_similarity_trial20261204.genre_cosine_without_drama(f.genreids,t.genreids) AS sim');
 EXECUTE v_newmain;
 EXECUTE v_newaspect;
 IF p2_similarity_trial20261204.genre_cosine_without_drama(ARRAY[7],ARRAY[7])<>0
 OR p2_similarity_trial20261204.genre_cosine_without_drama(ARRAY[7],ARRAY[7,15])<>0
 OR p2_similarity_trial20261204.genre_cosine_without_drama(ARRAY[7,15],ARRAY[15])<>1
 OR p2_similarity_trial20261204.genre_cosine_without_drama(ARRAY[]::int[],ARRAY[7])<>0 THEN RAISE EXCEPTION 'Genre edge-case verification failed'; END IF;
 -- A film whose only genre is Drama must not contribute any genre neighbors.
 IF EXISTS(SELECT 1 FROM p2_similarity_trial20261204.aspect_neighbors(5951,2,NULL,100)) THEN RAISE EXCEPTION 'Drama-only preference still contributes'; END IF;
 CREATE TEMP TABLE yjx_nodrama_top10 ON COMMIT DROP AS SELECT * FROM p2_similarity_trial20261204.recommend_movies(13,10,100);
 v_expected:=pg_read_file('E:/chatgpt/database/project2/data/task3_yjx_20261206/without_drama/numpy_reference.json')::jsonb;
 IF (SELECT count(*) FROM yjx_nodrama_top10)<>10 OR EXISTS(
  SELECT 1 FROM yjx_nodrama_top10 a FULL JOIN jsonb_to_recordset(v_expected->'recommendations') AS e(rank_no int,movieid int,score double precision,positive_support double precision,negative_penalty double precision) USING(rank_no)
  WHERE a.movieid IS DISTINCT FROM e.movieid OR abs(a.score-e.score)>0.000001 OR abs(a.positive_support-e.positive_support)>0.000001 OR abs(a.negative_penalty-e.negative_penalty)>0.000001) THEN RAISE EXCEPTION 'Ranking differs from independent reference'; END IF;
 IF v_featurehash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) FROM p2_similarity_trial20261204.features f)
 OR v_feedbackhash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) FROM public.movie_feedback f)
 OR v_aspecthash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) FROM public.movie_feedback_aspects a)
 OR v_genrehash IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(g)::text,E'\n' ORDER BY movieid,genreid)) FROM public.movie_genres g) THEN RAISE EXCEPTION 'Stored features/feedback/genres changed'; END IF;
 COMMENT ON FUNCTION p2_similarity_trial20261204.genre_cosine_without_drama(integer[],integer[]) IS 'User-approved 2026-12-06: remove Drama (7) from both genre sets before cosine; empty sets score zero; source metadata retained.';
 CREATE TEMP TABLE nodrama_verification(payload jsonb) ON COMMIT DROP;
 INSERT INTO nodrama_verification VALUES(jsonb_build_object('applied_at',clock_timestamp(),'excluded_genreid',7,'excluded_genre','Drama','stored_features_unchanged',true,'feedback_unchanged',true,'source_genres_unchanged',true,'empty_genres_score_zero',true,'yjx_top10_matches_numpy',true,'original_similar_movies',v_main,'original_aspect_neighbors',v_aspect,'new_similar_movies',v_newmain,'new_aspect_neighbors',v_newaspect));
 COPY nodrama_verification TO 'E:/chatgpt/database/project2/data/task3_yjx_20261206/without_drama/rule_verification.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $exclude_drama$;
