DO $recommend_user11_survey$
DECLARE v_uid int;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 SELECT memberid INTO STRICT v_uid FROM public.forum_members WHERE memberid=11 AND name='p2_user_trial_01';
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_uid)<>35 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_uid)<>47
 OR NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('p2_similarity_trial20261204.genre_cosine_without_drama(integer[],integer[])')) THEN RAISE EXCEPTION 'Unexpected preferences or genre rule'; END IF;
 CREATE TEMP TABLE yjx_updated_details ON COMMIT DROP AS SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(v_uid,100);
 CREATE TEMP TABLE yjx_updated_top10 ON COMMIT DROP AS SELECT * FROM p2_similarity_trial20261204.recommend_movies(v_uid,10,100);
 IF (SELECT count(DISTINCT movieid) FROM yjx_updated_top10)<>10 OR EXISTS(SELECT 1 FROM yjx_updated_top10 r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=v_uid) THEN RAISE EXCEPTION 'Invalid recommendations'; END IF;
 CREATE TEMP TABLE yjx_updated_preferences(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_updated_preferences SELECT jsonb_build_object('memberid',v_uid,'user_name','p2_user_trial_01','read_only_run',true,
 'ratings',(SELECT jsonb_agg(to_jsonb(f)) FROM public.movie_feedback f WHERE memberid=v_uid),
 'choices',(SELECT jsonb_agg(to_jsonb(a)) FROM public.movie_feedback_aspects a WHERE memberid=v_uid),
 'person_credits',(SELECT jsonb_agg(to_jsonb(c)) FROM public.credits c WHERE c.peopleid IN(SELECT c2.peopleid FROM public.credits c2 JOIN public.movie_feedback_aspects a ON a.movieid=c2.movieid AND a.memberid=v_uid WHERE (a.aspectid=3 AND c2.credited_as='D') OR (a.aspectid=4 AND c2.credited_as='A'))));
 COPY yjx_updated_preferences TO 'E:/chatgpt/database/project2/data/task3_user11_survey_20261206/recommendation_trial/saved_preferences.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
 CREATE TEMP TABLE yjx_updated_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_updated_export SELECT jsonb_build_object('memberid',v_uid,'user_name','p2_user_trial_01','movies',35,'choices',47,'negative_choices',17,'excluded_genre','Drama',
 'candidate_count',(SELECT count(DISTINCT movieid) FROM yjx_updated_details WHERE liked),
 'recommendations',(SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('description',m.description,
 'tmdb_id',(SELECT external_id FROM public.movie_external_ids e WHERE source='tmdb' AND movieid=r.movieid),
 'aliases',(SELECT jsonb_agg(title) FROM public.alt_titles WHERE movieid=r.movieid),
 'sources',(SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('reference_title',sm.title,'aspect_name',a.aspect_name) ORDER BY d.contribution DESC,d.reasonid)
 FROM yjx_updated_details d JOIN public.movies sm ON sm.movieid=d.feedback_movieid JOIN public.feedback_aspects a USING(aspectid) WHERE d.movieid=r.movieid)) ORDER BY rank_no)
 FROM yjx_updated_top10 r JOIN public.movies m USING(movieid)),
 'all_contributions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY reasonid,movieid) FROM yjx_updated_details d));
 COPY yjx_updated_export TO 'E:/chatgpt/database/project2/data/task3_user11_survey_20261206/recommendation_trial/recommendation_sql.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $recommend_user11_survey$;
