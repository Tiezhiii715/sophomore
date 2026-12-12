-- Random initial preference sample, not recommendations or a popularity sample.
DO $draw_feedback_sample$
DECLARE v_payload jsonb;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 CREATE TEMP TABLE initial_preference_draw ON COMMIT DROP AS
 SELECT row_number() OVER()::integer AS sample_no,chosen.* FROM (
   SELECT m.movieid,m.title,m.year_released,m.country,m.description,
      (SELECT external_id FROM public.movie_external_ids e WHERE e.movieid=m.movieid AND e.source='tmdb') AS tmdb_id,
      (SELECT jsonb_agg(a.title ORDER BY a.title) FROM public.alt_titles a WHERE a.movieid=m.movieid) AS aliases
   FROM public.movies m ORDER BY random() LIMIT 25
 ) chosen;
 IF (SELECT count(*) FROM initial_preference_draw)<>25
 OR (SELECT count(DISTINCT movieid) FROM initial_preference_draw)<>25 THEN
   RAISE EXCEPTION 'Expected 25 distinct movies';
 END IF;
 v_payload:=jsonb_build_object('database',current_database(),'drawn_at',clock_timestamp(),
   'catalog_movies',(SELECT count(*) FROM public.movies),
   'method','ORDER BY random() LIMIT 25 over all current public.movies; no popularity, country or genre filtering.',
   'movies',(SELECT jsonb_agg(to_jsonb(t) ORDER BY sample_no) FROM initial_preference_draw t));
 CREATE TEMP TABLE preference_draw_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO preference_draw_export VALUES(v_payload);
 COPY preference_draw_export TO 'E:/chatgpt/database/project2/data/task3_user_trial_20261205/random_25_sql.csv'
   WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$draw_feedback_sample$;
