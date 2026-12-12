-- User decision 2026-12-10: independent genre votes use 0.1.
-- Overall similarity remains 91% synopsis / 4% genres / 5% directors.
DO $adopt_genre_point_one$
DECLARE v_old text;v_new text;v_expr text;v_beforehash text;v_afterhash text;
 v_neighbors text;v_similar text;v_expected jsonb;v_uid integer;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 PERFORM pg_advisory_xact_lock(20261210,1001);
 SELECT replace(pg_get_functiondef('p2_similarity_trial20261204.recommendation_contributions(integer,integer)'::regprocedure),chr(13),'') INTO v_old;
 IF position('CASE WHEN p.aspectid=2' IN v_old)>0 THEN RAISE EXCEPTION 'Genre multiplier already present; inspect before rerunning'; END IF;
 v_expr:='n.neighbor_rank,n.similarity,n.magnitude,';
 IF position(v_expr IN v_old)=0 OR position('CASE WHEN p.liked THEN n.magnitude ELSE -n.magnitude END' IN v_old)=0 THEN RAISE EXCEPTION 'Unexpected contribution definition'; END IF;
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=11)<>35
 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=11)<>47
 OR (SELECT count(*) FROM public.movie_feedback WHERE memberid=12)<>8
 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=12)<>12 THEN RAISE EXCEPTION 'Saved preference counts changed'; END IF;
 v_neighbors:=pg_get_functiondef('p2_similarity_trial20261204.aspect_neighbors(integer,integer,integer,integer)'::regprocedure);
 v_similar:=pg_get_functiondef('p2_similarity_trial20261204.similar_movies(integer,integer)'::regprocedure);
 SELECT md5(jsonb_build_object(
  'feedback',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f),
  'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a))::text) INTO v_beforehash;
 CREATE TEMP TABLE genre_adoption_before ON COMMIT DROP AS
 SELECT u.memberid,d.* FROM (VALUES(11),(12),(13)) u(memberid)
 CROSS JOIN LATERAL p2_similarity_trial20261204.recommendation_contributions(u.memberid,100) d;
 CREATE TEMP TABLE genre_adoption_expected ON COMMIT DROP AS
 SELECT memberid,reasonid,feedback_movieid,aspectid,peopleid,liked,movieid,neighbor_rank,similarity,
 magnitude*CASE WHEN aspectid=2 THEN 0.1::numeric ELSE 1::numeric END AS magnitude,
 contribution*CASE WHEN aspectid=2 THEN 0.1::numeric ELSE 1::numeric END AS contribution
 FROM genre_adoption_before;
 v_new:=replace(v_old,v_expr,'n.neighbor_rank,n.similarity,n.magnitude * CASE WHEN p.aspectid=2 THEN 0.1::numeric ELSE 1::numeric END,');
 v_new:=replace(v_new,'CASE WHEN p.liked THEN n.magnitude ELSE -n.magnitude END',
  '(CASE WHEN p.liked THEN n.magnitude ELSE -n.magnitude END) * CASE WHEN p.aspectid=2 THEN 0.1::numeric ELSE 1::numeric END');
 EXECUTE v_new;
 CREATE TEMP TABLE genre_adoption_actual ON COMMIT DROP AS
 SELECT u.memberid,d.* FROM (VALUES(11),(12),(13)) u(memberid)
 CROSS JOIN LATERAL p2_similarity_trial20261204.recommendation_contributions(u.memberid,100) d;
 IF EXISTS((SELECT * FROM genre_adoption_expected EXCEPT SELECT * FROM genre_adoption_actual)
 UNION ALL (SELECT * FROM genre_adoption_actual EXCEPT SELECT * FROM genre_adoption_expected)) THEN RAISE EXCEPTION 'Contribution scaling verification failed'; END IF;
 CREATE TEMP TABLE genre_adoption_top10 ON COMMIT DROP AS
 SELECT u.memberid,r.* FROM (VALUES(11),(12),(13)) u(memberid)
 CROSS JOIN LATERAL p2_similarity_trial20261204.recommend_movies(u.memberid,10,100) r;
 FOREACH v_uid IN ARRAY ARRAY[11,12] LOOP
  v_expected:=pg_read_file(CASE v_uid WHEN 11 THEN 'E:/chatgpt/database/project2/data/task3_genre_0_1_adopted_20261210/user11/numpy_reference.json'
   ELSE 'E:/chatgpt/database/project2/data/task3_mcr_20261206/genre_0_1_trial/numpy_reference.json' END)::jsonb;
  IF (SELECT count(*) FROM genre_adoption_top10 WHERE memberid=v_uid)<>10 OR EXISTS(
   SELECT 1 FROM (SELECT * FROM genre_adoption_top10 WHERE memberid=v_uid) a
   FULL JOIN jsonb_to_recordset(v_expected->'recommendations') e(rank_no int,movieid int,score numeric,positive_support numeric,negative_penalty numeric) USING(rank_no)
   WHERE a.movieid IS DISTINCT FROM e.movieid OR a.score IS DISTINCT FROM e.score
    OR a.positive_support IS DISTINCT FROM e.positive_support OR a.negative_penalty IS DISTINCT FROM e.negative_penalty
  ) THEN RAISE EXCEPTION 'User % result differs from independent reference',v_uid; END IF;
 END LOOP;
 SELECT md5(jsonb_build_object(
  'feedback',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f),
  'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a))::text) INTO v_afterhash;
 IF v_beforehash IS DISTINCT FROM v_afterhash
 OR v_neighbors IS DISTINCT FROM pg_get_functiondef('p2_similarity_trial20261204.aspect_neighbors(integer,integer,integer,integer)'::regprocedure)
 OR v_similar IS DISTINCT FROM pg_get_functiondef('p2_similarity_trial20261204.similar_movies(integer,integer)'::regprocedure) THEN RAISE EXCEPTION 'Preferences or neighbor/similarity functions changed'; END IF;
 COMMENT ON FUNCTION p2_similarity_trial20261204.recommendation_contributions(integer,integer)
 IS 'User approved 2026-12-10: independent genre magnitude and signed contribution multiplied by 0.1; other aspects unchanged; Overall 91/4/5 unchanged.';
 COMMENT ON FUNCTION p2_similarity_trial20261204.recommend_movies(integer,integer,integer)
 IS 'Additive signed aspect contributions; independent genre votes x0.1; content/Overall rank votes x1; director/actor match +/-0.7; no diversity rerank or count normalization.';
 CREATE TEMP TABLE genre_adoption_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO genre_adoption_export SELECT jsonb_build_object(
  'status','applied_and_verified','applied_at',clock_timestamp(),'genre_independent_multiplier',0.1,
  'overall_weights',jsonb_build_object('synopsis',0.91,'genres',0.04,'directors',0.05),
  'preferences_unchanged',true,'neighbor_and_overall_functions_unchanged',true,
  'all_contributions_scaled_exactly',true,'checked_contributions',(SELECT count(*) FROM genre_adoption_actual),
  'user11_and_mcr_top10_match_numpy',true,'original_contribution_function',v_old,'new_contribution_function',v_new,
  'users',(SELECT jsonb_agg(jsonb_build_object('memberid',u.memberid,'read_only_run',true,
   'user_name',(SELECT name FROM public.forum_members WHERE memberid=u.memberid),
   'ratings',(SELECT jsonb_agg(to_jsonb(f)) FROM public.movie_feedback f WHERE memberid=u.memberid),
   'choices',(SELECT jsonb_agg(to_jsonb(a)) FROM public.movie_feedback_aspects a WHERE memberid=u.memberid),
   'person_credits',(SELECT jsonb_agg(to_jsonb(c)) FROM public.credits c WHERE c.peopleid IN(
     SELECT c2.peopleid FROM public.credits c2 JOIN public.movie_feedback_aspects a ON a.movieid=c2.movieid AND a.memberid=u.memberid
     WHERE (a.aspectid=3 AND c2.credited_as='D') OR (a.aspectid=4 AND c2.credited_as='A'))),
   'recommendations',(SELECT jsonb_agg(to_jsonb(t)||jsonb_build_object('description',m.description,
     'sources',(SELECT jsonb_agg(to_jsonb(d)) FROM genre_adoption_actual d WHERE d.memberid=u.memberid AND d.movieid=t.movieid)) ORDER BY rank_no)
      FROM genre_adoption_top10 t JOIN public.movies m USING(movieid) WHERE t.memberid=u.memberid),
   'all_contributions',(SELECT jsonb_agg(to_jsonb(d)) FROM genre_adoption_actual d WHERE memberid=u.memberid),
   'candidate_count',(SELECT count(DISTINCT movieid) FROM genre_adoption_actual WHERE memberid=u.memberid AND liked)
  ) ORDER BY u.memberid) FROM (VALUES(11),(12),(13)) u(memberid)));
 COPY genre_adoption_export TO 'E:/chatgpt/database/project2/data/task3_genre_0_1_adopted_20261210/database_verification.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $adopt_genre_point_one$;
