-- Frozen unseen-query test: no retuning, no persistent table changes.
DO $validate_five$
DECLARE
 v_weights jsonb; v_table record; v_hash text;
 v_before jsonb:='{}'::jsonb; v_after jsonb:='{}'::jsonb;
 v_metadata jsonb;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 IF encode(sha256(convert_to(pg_read_file('E:/chatgpt/database/project2/data/weight_search_100_20261205/training_result.json'),'UTF8')),'hex')
    <>'e8a864cd09950ba121507265f9d2f75d66341f2e6d08dc7c36bf04548e08f8d5' THEN
   RAISE EXCEPTION 'Frozen training result changed';
 END IF;
 v_weights:=pg_read_file('E:/chatgpt/database/project2/data/weight_search_100_20261205/training_result.json')::jsonb;
 IF v_weights->'selected_weights'<>'{"synopsis":0.73,"genres":0.18,"directors":0.09}'::jsonb THEN
   RAISE EXCEPTION 'Unexpected test weights';
 END IF;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('LOCK TABLE public.%I IN SHARE MODE',v_table.tablename);
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_before:=v_before||jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 CREATE TEMP TABLE validation_targets(query_no integer PRIMARY KEY,movieid integer UNIQUE NOT NULL,expected_title text NOT NULL,expected_year integer NOT NULL) ON COMMIT DROP;
 INSERT INTO validation_targets VALUES
   (1,9271,'Dolittle',2020),(2,9399,'Ava',2020),(3,9611,'A Boy Called Christmas',2021),
   (4,10667,'狗阵',2024),(5,252,'We Feed the World',2005);
 IF EXISTS(SELECT 1 FROM validation_targets t LEFT JOIN public.movies m USING(movieid)
    WHERE m.movieid IS NULL OR lower(m.title)<>lower(t.expected_title) OR m.year_released<>t.expected_year)
 OR EXISTS(SELECT 1 FROM validation_targets t, jsonb_array_elements_text(
    pg_read_file('E:/chatgpt/database/project2/data/weight_search_100_20261205/frozen_config.json')::jsonb->'training_queries') j
    WHERE t.movieid=j.value::integer) THEN
   RAISE EXCEPTION 'Target identity mismatch or target used for training';
 END IF;
 IF (SELECT count(*) FROM public.movies)<>9951 OR (SELECT count(*) FROM p2_similarity_trial20261204.features)<>9951
 OR EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features f LEFT JOIN public.movies m USING(movieid)
    WHERE m.movieid IS NULL OR f.synopsis_sha256<>encode(sha256(convert_to(m.description,'UTF8')),'hex')
    OR f.genreids<>ARRAY(SELECT genreid FROM public.movie_genres g WHERE g.movieid=f.movieid ORDER BY genreid)
    OR f.directorids<>ARRAY(SELECT peopleid FROM public.credits c WHERE c.movieid=f.movieid AND c.credited_as='D' ORDER BY peopleid)) THEN
   RAISE EXCEPTION 'Stored features are not aligned with current movie data';
 END IF;
 -- Request every other film from the existing function, then re-rank with 73/18/9.
 -- Ranking only its default top 10 would be incorrect and is deliberately avoided.
 CREATE TEMP TABLE validation_all ON COMMIT DROP AS
   SELECT t.query_no,t.movieid AS target_movieid,t.expected_title AS target_title,t.expected_year AS target_year,
     r.movieid,r.title,r.year_released,m.country,
     r.synopsis_similarity,r.genre_similarity,r.director_similarity,
     0.73*r.synopsis_similarity+0.18*r.genre_similarity+0.09*r.director_similarity AS similarity,
     r.common_genres,r.common_directors
   FROM validation_targets t
   CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies_minilm_80_17_3(t.movieid,9950) r
   JOIN public.movies m ON m.movieid=r.movieid;
 IF (SELECT count(*) FROM validation_all)<>49750 THEN RAISE EXCEPTION 'Candidate coverage mismatch'; END IF;
 CREATE TEMP TABLE validation_results ON COMMIT DROP AS
   SELECT * FROM (
    SELECT query_no,target_movieid,target_title,target_year,
      row_number() OVER(PARTITION BY target_movieid ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC)::integer AS rank_no,
      movieid,title,year_released,country,similarity,synopsis_similarity,genre_similarity,director_similarity,
      common_genres,common_directors
    FROM validation_all
   ) ranked WHERE rank_no<=10;
 IF (SELECT count(*) FROM validation_results)<>50
 OR EXISTS(SELECT target_movieid FROM validation_results GROUP BY target_movieid HAVING count(*)<>10 OR count(DISTINCT movieid)<>10)
 OR EXISTS(SELECT 1 FROM validation_results WHERE movieid=target_movieid OR similarity IS NULL) THEN
   RAISE EXCEPTION 'Invalid test result coverage';
 END IF;
 FOR v_table IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
   EXECUTE format('SELECT md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' ORDER BY md5(to_jsonb(t)::text)),'''')) FROM public.%I t',v_table.tablename) INTO STRICT v_hash;
   v_after:=v_after||jsonb_build_object(v_table.tablename,v_hash);
 END LOOP;
 IF v_before<>v_after THEN RAISE EXCEPTION 'Public data changed during validation'; END IF;
 v_metadata:=jsonb_build_object('database',current_database(),'queried_at',clock_timestamp(),
   'weights',v_weights->'selected_weights','weights_frozen_at',v_weights->'frozen_at',
   'frozen_training_result_sha256','e8a864cd09950ba121507265f9d2f75d66341f2e6d08dc7c36bf04548e08f8d5',
   'queries',5,'catalog_movies',9951,'candidates_per_query',9950,'ranked_rows',50,
   'actual_postgresql_query',true,'self_movies_excluded',true,'ten_distinct_results_per_query',true,
   'targets_not_used_in_training',true,'public_data_unchanged',true,'public_table_fingerprints',v_after,
   'tie_breaking','total DESC, synopsis DESC, movieid ASC',
   'reference_lists_used_for_ranking',false,
   'targets',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object(
      'query_no',t.query_no,'genres',(SELECT jsonb_agg(g.genre_name ORDER BY g.genreid) FROM public.movie_genres mg JOIN public.genres g USING(genreid) WHERE mg.movieid=m.movieid),
      'directors',(SELECT jsonb_agg(p.display_name ORDER BY p.peopleid) FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=m.movieid AND c.credited_as='D')
     ) ORDER BY t.query_no) FROM validation_targets t JOIN public.movies m USING(movieid)));
 COPY (SELECT * FROM validation_results ORDER BY query_no,rank_no)
   TO 'E:/chatgpt/database/project2/data/validation_5_20261205/sql_results.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 CREATE TEMP TABLE validation_metadata(metadata jsonb) ON COMMIT DROP;
 INSERT INTO validation_metadata VALUES(v_metadata);
 COPY validation_metadata TO 'E:/chatgpt/database/project2/data/validation_5_20261205/sql_metadata.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
 RAISE NOTICE 'Five-movie validation saved: 5 queries, 50 rows, weights 73/18/9, source data unchanged.';
END
$validate_five$;
