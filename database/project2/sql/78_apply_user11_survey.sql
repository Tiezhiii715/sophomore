-- Requires action-time confirmation for removing reasonid44 only.
-- Convert the retained Spirited Away reason15 to Overall, retaining its history id.
DO $apply_user11_survey$
DECLARE v_input jsonb;v_pre jsonb;v_before jsonb;v_after jsonb;v_unmentioned jsonb;v_count int;
BEGIN
 IF current_database()<>'project2' OR NOT EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=11 AND name='p2_user_trial_01') THEN RAISE EXCEPTION 'Wrong database/user'; END IF;
 LOCK TABLE public.movie_feedback,public.movie_feedback_aspects IN SHARE ROW EXCLUSIVE MODE;
 v_input:=pg_read_file('E:/chatgpt/database/project2/data/task3_user11_survey_20261206/confirmed_input.json')::jsonb;
 v_pre:=pg_read_file('E:/chatgpt/database/project2/data/task3_user11_survey_20261206/preflight.json')::jsonb;
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=11)<>20 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=11)<>28
 OR EXISTS(SELECT to_jsonb(f) FROM public.movie_feedback f WHERE memberid=11 EXCEPT SELECT value FROM jsonb_array_elements(v_pre->'ratings'))
 OR EXISTS(SELECT to_jsonb(a) FROM public.movie_feedback_aspects a WHERE memberid=11 EXCEPT SELECT value FROM jsonb_array_elements(v_pre->'choices')) THEN RAISE EXCEPTION 'User11 preferences changed after preflight'; END IF;
 SELECT jsonb_build_object('ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f WHERE memberid<>11),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid<>11)) INTO v_before;
 CREATE TEMP TABLE survey_movies ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_input->'movies') AS r(movieid int,tmdb_id text,year int,liked boolean);
 CREATE TEMP TABLE survey_choices ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_input->'normalized_choices') AS r(movieid int,aspectid int,peopleid int,liked boolean);
 IF (SELECT count(*) FROM survey_movies)<>22 OR (SELECT count(*) FROM survey_choices)<>27 OR EXISTS(SELECT 1 FROM survey_movies r WHERE NOT EXISTS(SELECT 1 FROM public.movies m JOIN public.movie_external_ids e USING(movieid) JOIN p2_similarity_trial20261204.features f USING(movieid) WHERE m.movieid=r.movieid AND m.year_released=r.year AND e.source='tmdb' AND e.external_id=r.tmdb_id)) THEN RAISE EXCEPTION 'Survey identities differ'; END IF;
 SELECT jsonb_build_object('ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=11 AND movieid NOT IN(SELECT movieid FROM survey_movies)),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid=11 AND movieid NOT IN(SELECT movieid FROM survey_movies))) INTO v_unmentioned;
 -- Exact approved deletion: one surplus old genre choice on Spirited Away.
 DELETE FROM public.movie_feedback_aspects WHERE reasonid=44 AND memberid=11 AND movieid=1430 AND aspectid=2 AND peopleid IS NULL AND liked;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_count<>1 THEN RAISE EXCEPTION 'Expected exact Spirited Away surplus row'; END IF;
 INSERT INTO public.movie_feedback(memberid,movieid,liked) SELECT 11,movieid,liked FROM survey_movies ON CONFLICT(memberid,movieid) DO UPDATE SET liked=excluded.liked;
 CREATE TEMP TABLE survey_first_choice ON COMMIT DROP AS SELECT c.*,row_number() OVER(PARTITION BY movieid ORDER BY aspectid,peopleid NULLS FIRST) AS rn FROM survey_choices c;
 UPDATE public.movie_feedback_aspects a SET aspectid=e.aspectid,peopleid=e.peopleid,liked=e.liked FROM survey_first_choice e WHERE a.memberid=11 AND a.movieid=e.movieid AND e.rn=1;
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_count<>7 THEN RAISE EXCEPTION 'Expected seven existing movie choices to update'; END IF;
 INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked)
 SELECT 11,e.movieid,e.aspectid,e.peopleid,e.liked FROM survey_choices e WHERE NOT EXISTS(SELECT 1 FROM public.movie_feedback_aspects a WHERE a.memberid=11 AND a.movieid=e.movieid AND a.aspectid=e.aspectid AND a.peopleid IS NOT DISTINCT FROM e.peopleid);
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_count<>20 OR (SELECT count(*) FROM public.movie_feedback WHERE memberid=11)<>35 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=11)<>47 THEN RAISE EXCEPTION 'Unexpected final preference counts'; END IF;
 IF EXISTS(SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=11 AND movieid IN(SELECT movieid FROM survey_movies) EXCEPT SELECT movieid,aspectid,peopleid,liked FROM survey_choices)
 OR EXISTS(SELECT movieid,aspectid,peopleid,liked FROM survey_choices EXCEPT SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=11) THEN RAISE EXCEPTION 'Saved aspects differ from survey'; END IF;
 IF v_unmentioned IS DISTINCT FROM (SELECT jsonb_build_object('ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=11 AND movieid NOT IN(SELECT movieid FROM survey_movies)),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid=11 AND movieid NOT IN(SELECT movieid FROM survey_movies)))) THEN RAISE EXCEPTION 'Unmentioned preferences changed'; END IF;
 SELECT jsonb_build_object('ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f WHERE memberid<>11),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid<>11)) INTO v_after;
 IF v_before IS DISTINCT FROM v_after THEN RAISE EXCEPTION 'Other users changed'; END IF;
 CREATE TEMP TABLE user11_survey_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO user11_survey_export SELECT jsonb_build_object('memberid',11,'survey_movies',22,'survey_choices',27,'deleted_surplus_reasonid',44,'unmentioned_preferences_unchanged',true,'other_users_unchanged',true,
 'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=11),
 'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,aspectid) FROM public.movie_feedback_aspects a WHERE memberid=11));
 COPY user11_survey_export TO 'E:/chatgpt/database/project2/data/task3_user11_survey_20261206/saved_preferences.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $apply_user11_survey$;
