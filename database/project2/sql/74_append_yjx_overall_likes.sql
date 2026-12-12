DO $append_yjx_overall_likes$
DECLARE v_input jsonb;v_before jsonb;v_after jsonb;v_yjx_before jsonb;v_choices_before jsonb;v_new int;v_count int;
BEGIN
 IF current_database()<>'project2' OR NOT EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=13 AND name='yjx') THEN RAISE EXCEPTION 'Wrong database/user'; END IF;
 v_input:=pg_read_file('E:/chatgpt/database/project2/data/task3_yjx_additional_20261206/confirmed_input.json')::jsonb;
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=13)<>14 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=13)<>39 THEN RAISE EXCEPTION 'Existing preferences changed; inspect before appending'; END IF;
 SELECT jsonb_build_object('ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f WHERE memberid<>13),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid<>13)) INTO v_before;
 SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) INTO v_yjx_before FROM public.movie_feedback f WHERE memberid=13;
 SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) INTO v_choices_before FROM public.movie_feedback_aspects a WHERE memberid=13;
 CREATE TEMP TABLE yjx_add_requested ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_input->'movies') AS r(sample_no int,movieid int,tmdb_id text,year int,liked boolean,aspectid int);
 IF (SELECT count(*) FROM yjx_add_requested)<>16 OR (SELECT count(DISTINCT movieid) FROM yjx_add_requested)<>16
 OR EXISTS(SELECT 1 FROM yjx_add_requested r WHERE r.liked IS DISTINCT FROM true OR r.aspectid<>5 OR NOT EXISTS(SELECT 1 FROM public.movies m JOIN public.movie_external_ids e USING(movieid) JOIN p2_similarity_trial20261204.features f USING(movieid) WHERE m.movieid=r.movieid AND m.year_released=r.year AND e.source='tmdb' AND e.external_id=r.tmdb_id AND f.embedding_jina IS NOT NULL)) THEN RAISE EXCEPTION 'Input identities differ'; END IF;
 IF (SELECT count(*) FROM yjx_add_requested r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=13)<>1
 OR NOT EXISTS(SELECT 1 FROM yjx_add_requested r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=13 AND f.movieid=5951 AND f.liked) THEN RAISE EXCEPTION 'Expected only Dead Poets Society to be already rated'; END IF;
 CREATE TEMP TABLE yjx_new_overall ON COMMIT DROP AS SELECT r.movieid FROM yjx_add_requested r WHERE NOT EXISTS(SELECT 1 FROM public.movie_feedback f WHERE f.memberid=13 AND f.movieid=r.movieid);
 INSERT INTO public.movie_feedback(memberid,movieid,liked) SELECT 13,movieid,true FROM yjx_new_overall;
 GET DIAGNOSTICS v_new=ROW_COUNT;
 INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked) SELECT 13,movieid,5,NULL,true FROM yjx_new_overall;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_new<>15 OR v_count<>15 OR (SELECT count(*) FROM public.movie_feedback WHERE memberid=13)<>29 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=13)<>54
 OR EXISTS(SELECT 1 FROM yjx_new_overall r WHERE NOT EXISTS(SELECT 1 FROM public.movie_feedback_aspects a WHERE a.memberid=13 AND a.movieid=r.movieid AND a.aspectid=5 AND a.peopleid IS NULL AND a.liked)) THEN RAISE EXCEPTION 'Unexpected appended preference count'; END IF;
 IF v_yjx_before IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE f.memberid=13 AND f.movieid NOT IN(SELECT movieid FROM yjx_new_overall))
 OR v_choices_before IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE a.memberid=13 AND a.movieid NOT IN(SELECT movieid FROM yjx_new_overall)) THEN RAISE EXCEPTION 'Existing yjx preferences changed'; END IF;
 SELECT jsonb_build_object('ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f WHERE memberid<>13),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid<>13)) INTO v_after;
 IF v_before IS DISTINCT FROM v_after THEN RAISE EXCEPTION 'Other users changed'; END IF;
 CREATE TEMP TABLE yjx_append_verification(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_append_verification SELECT jsonb_build_object('memberid',13,'user_name','yjx','added_overall_likes',15,'duplicate_skipped_movieid',5951,'existing_yjx_preferences_unchanged',true,'other_users_unchanged',true,
 'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=13),
 'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,aspectid) FROM public.movie_feedback_aspects a WHERE memberid=13),
 'added_movies',(SELECT jsonb_agg(jsonb_build_object('movieid',r.movieid,'title',m.title,'year',m.year_released) ORDER BY r.movieid) FROM yjx_new_overall r JOIN public.movies m USING(movieid)));
 COPY yjx_append_verification TO 'E:/chatgpt/database/project2/data/task3_yjx_additional_20261206/saved_preferences.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $append_yjx_overall_likes$;
