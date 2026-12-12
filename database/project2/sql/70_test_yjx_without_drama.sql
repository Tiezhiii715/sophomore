DO $test_yjx_without_drama$
DECLARE v_uid int;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 SELECT memberid INTO STRICT v_uid FROM public.forum_members WHERE name='yjx';
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_uid)<>14 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_uid)<>39 THEN RAISE EXCEPTION 'Unexpected input count'; END IF;
 CREATE TEMP TABLE yjx_score_details ON COMMIT DROP AS SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(v_uid,100);
 CREATE TEMP TABLE yjx_top10 ON COMMIT DROP AS SELECT * FROM p2_similarity_trial20261204.recommend_movies(v_uid,10,100);
 IF (SELECT count(DISTINCT movieid) FROM yjx_top10)<>10 OR EXISTS(SELECT 1 FROM yjx_top10 r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=v_uid) THEN RAISE EXCEPTION 'Invalid recommendation list'; END IF;
 CREATE TEMP TABLE yjx_recommendation_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_recommendation_export SELECT jsonb_build_object('memberid',v_uid,'user_name','yjx','movies',14,'choices',39,'negative_choices',3,
 'candidate_count',(SELECT count(DISTINCT movieid) FROM yjx_score_details WHERE liked),
 'recommendations',(SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('description',m.description,
 'tmdb_id',(SELECT external_id FROM public.movie_external_ids e WHERE source='tmdb' AND movieid=r.movieid),
 'aliases',(SELECT jsonb_agg(title) FROM public.alt_titles WHERE movieid=r.movieid),
 'sources',(SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('reference_title',sm.title,'aspect_name',a.aspect_name) ORDER BY d.contribution DESC,d.reasonid)
 FROM yjx_score_details d JOIN public.movies sm ON sm.movieid=d.feedback_movieid JOIN public.feedback_aspects a USING(aspectid) WHERE d.movieid=r.movieid)) ORDER BY rank_no)
 FROM yjx_top10 r JOIN public.movies m USING(movieid)),
 'all_contributions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY reasonid,movieid) FROM yjx_score_details d));
 COPY yjx_recommendation_export TO 'E:/chatgpt/database/project2/data/task3_yjx_20261206/without_drama/recommendation_sql.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $test_yjx_without_drama$;
