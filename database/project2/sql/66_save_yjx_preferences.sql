DO $save_yjx$
DECLARE v_input jsonb;v_uid int;v_before text;v_after text;v_abefore text;v_aafter text;
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 v_input:=pg_read_file('E:/chatgpt/database/project2/data/task3_yjx_20261206/confirmed_input.json')::jsonb;
 LOCK TABLE public.forum_members IN SHARE ROW EXCLUSIVE MODE;
 IF EXISTS(SELECT 1 FROM public.forum_members WHERE name='yjx') THEN RAISE EXCEPTION 'User exists; inspect before changing'; END IF;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_before FROM public.movie_feedback f;
 SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_abefore FROM public.movie_feedback_aspects a;
 CREATE TEMP TABLE yjx_expected_films ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_input->'movies') AS f(movieid int,tmdb_id text,year int,liked boolean);
 CREATE TEMP TABLE yjx_expected_aspects ON COMMIT DROP AS SELECT * FROM jsonb_to_recordset(v_input->'normalized_choices') AS a(movieid int,aspectid int,peopleid int,liked boolean);
 IF (SELECT count(*) FROM yjx_expected_films)<>14 OR (SELECT count(*) FROM yjx_expected_aspects)<>39
 OR EXISTS(SELECT 1 FROM yjx_expected_films f WHERE NOT EXISTS(SELECT 1 FROM public.movies m JOIN public.movie_external_ids e USING(movieid) WHERE m.movieid=f.movieid AND m.year_released=f.year AND e.source='tmdb' AND e.external_id=f.tmdb_id)) THEN RAISE EXCEPTION 'Movie identity mismatch'; END IF;
 SELECT coalesce(max(memberid),0)+1 INTO v_uid FROM public.forum_members;
 INSERT INTO public.forum_members(memberid,name,registered) VALUES(v_uid,'yjx',DATE '2026-12-06');
 INSERT INTO public.movie_feedback(memberid,movieid,liked) SELECT v_uid,movieid,liked FROM yjx_expected_films;
 INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked) SELECT v_uid,movieid,aspectid,peopleid,liked FROM yjx_expected_aspects;
 IF EXISTS(SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=v_uid EXCEPT SELECT movieid,aspectid,peopleid,liked FROM yjx_expected_aspects)
 OR EXISTS(SELECT movieid,aspectid,peopleid,liked FROM yjx_expected_aspects EXCEPT SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=v_uid)
 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_uid)<>39 THEN RAISE EXCEPTION 'Saved choices differ'; END IF;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_after FROM public.movie_feedback f WHERE memberid<>v_uid;
 SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_aafter FROM public.movie_feedback_aspects a WHERE memberid<>v_uid;
 IF v_before IS DISTINCT FROM v_after OR v_abefore IS DISTINCT FROM v_aafter THEN RAISE EXCEPTION 'Other users changed'; END IF;
 CREATE TEMP TABLE yjx_saved_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_saved_export SELECT jsonb_build_object('memberid',v_uid,'user_name','yjx','other_users_unchanged',true,
 'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=v_uid),
 'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,aspectid) FROM public.movie_feedback_aspects a WHERE memberid=v_uid),
 'person_credits',(SELECT jsonb_agg(to_jsonb(c)) FROM public.credits c WHERE c.peopleid IN(SELECT DISTINCT c2.peopleid FROM public.credits c2 JOIN yjx_expected_aspects a ON a.movieid=c2.movieid WHERE a.aspectid IN(3,4) AND ((a.aspectid=3 AND c2.credited_as='D') OR (a.aspectid=4 AND c2.credited_as='A')))));
 COPY yjx_saved_export TO 'E:/chatgpt/database/project2/data/task3_yjx_20261206/saved_preferences.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $save_yjx$;
