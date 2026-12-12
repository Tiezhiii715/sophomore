-- User confirmed: 主题 means genre; remove ONLY sample7's user11 rating.
-- Remaining Overall rows are UPDATED, not deleted; extra aspects are inserted.
DO $apply_user_aspect_input$
DECLARE
    v_input jsonb; v_preflight jsonb; v_rows integer; v_credit_added integer;
    v_other_before text; v_other_after text; v_other_aspects_before text; v_other_aspects_after text;
    v_people_count integer; v_movie_count integer; v_before_ratings jsonb; v_before_aspects jsonb;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    LOCK TABLE public.movie_feedback_aspects,public.movie_feedback IN SHARE ROW EXCLUSIVE MODE;
    v_input:=pg_read_file('E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/confirmed_input.json')::jsonb;
    v_preflight:=pg_read_file('E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/preflight.json')::jsonb;
    IF NOT EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=11 AND name='p2_user_trial_01') THEN RAISE EXCEPTION 'Unexpected user'; END IF;
    SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) INTO v_before_ratings FROM public.movie_feedback f WHERE memberid=11;
    SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,reasonid) INTO v_before_aspects FROM public.movie_feedback_aspects a WHERE memberid=11;
    IF v_before_ratings IS DISTINCT FROM v_preflight->'ratings' OR v_before_aspects IS DISTINCT FROM v_preflight->'aspects' THEN
        RAISE EXCEPTION 'User feedback changed after preflight';
    END IF;
    SELECT count(*) INTO v_people_count FROM public.people;
    SELECT count(*) INTO v_movie_count FROM public.movies;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_other_before FROM public.movie_feedback f WHERE memberid<>11;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_other_aspects_before FROM public.movie_feedback_aspects a WHERE memberid<>11;
    CREATE TEMP TABLE expected_aspect_choices ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(v_input->'normalized_choices')
        AS r(sample_no integer,movieid integer,aspectid integer,peopleid integer,liked boolean);
    CREATE TEMP TABLE expected_user_ratings ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(v_input->'preferences') AS r(sample_no integer,movieid integer,liked boolean);
    IF (SELECT count(*) FROM expected_aspect_choices)<>28 OR (SELECT count(*) FROM expected_user_ratings)<>20
       OR EXISTS(SELECT 1 FROM expected_aspect_choices WHERE aspectid=5 OR movieid=2921 OR liked IS NULL)
       OR (SELECT count(*) FROM expected_user_ratings WHERE liked)<>9 THEN RAISE EXCEPTION 'Unexpected normalized input'; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.people_external_ids WHERE peopleid=13396 AND source='tmdb' AND external_id='1519026')
       OR NOT EXISTS(SELECT 1 FROM public.movie_external_ids WHERE movieid=7369 AND source='tmdb' AND external_id='362682')
       OR (pg_read_file('E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/source_confirmation.json')::jsonb->>'actor_present')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Selected actor/cast evidence changed';
    END IF;
    -- Necessary catalog correction: reuse the existing canonical actor; add one credit.
    INSERT INTO public.credits(movieid,peopleid,credited_as) VALUES(7369,13396,'A') ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS v_credit_added=ROW_COUNT;

    -- Deletion scope explicitly confirmed by the user: one rating and its one choice.
    DELETE FROM public.movie_feedback_aspects WHERE memberid=11 AND movieid=2921;
    GET DIAGNOSTICS v_rows=ROW_COUNT;
    IF v_rows<>1 THEN RAISE EXCEPTION 'Expected one sample7 aspect'; END IF;
    DELETE FROM public.movie_feedback WHERE memberid=11 AND movieid=2921;
    GET DIAGNOSTICS v_rows=ROW_COUNT;
    IF v_rows<>1 THEN RAISE EXCEPTION 'Expected one sample7 rating'; END IF;

    CREATE TEMP TABLE ordered_aspect_choices ON COMMIT DROP AS SELECT e.*,
        row_number() OVER(PARTITION BY movieid ORDER BY aspectid,peopleid NULLS FIRST) AS choice_no
        FROM expected_aspect_choices e;
    UPDATE public.movie_feedback_aspects a SET aspectid=e.aspectid,peopleid=e.peopleid,liked=e.liked
        FROM ordered_aspect_choices e WHERE a.memberid=11 AND a.movieid=e.movieid AND e.choice_no=1;
    GET DIAGNOSTICS v_rows=ROW_COUNT;
    IF v_rows<>20 THEN RAISE EXCEPTION 'Expected 20 Overall rows converted to specific aspects'; END IF;
    INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked)
        SELECT 11,movieid,aspectid,peopleid,liked FROM ordered_aspect_choices WHERE choice_no>1;
    GET DIAGNOSTICS v_rows=ROW_COUNT;
    IF v_rows<>8 THEN RAISE EXCEPTION 'Expected 8 additional aspect rows'; END IF;

    IF EXISTS(SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=11
        EXCEPT SELECT movieid,aspectid,peopleid,liked FROM expected_aspect_choices)
       OR EXISTS(SELECT movieid,aspectid,peopleid,liked FROM expected_aspect_choices
        EXCEPT SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=11)
       OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=11)<>28 THEN
        RAISE EXCEPTION 'Saved aspect choices differ from user input';
    END IF;
    IF EXISTS(SELECT movieid,liked FROM public.movie_feedback WHERE memberid=11
        EXCEPT SELECT movieid,liked FROM expected_user_ratings)
       OR EXISTS(SELECT movieid,liked FROM expected_user_ratings
        EXCEPT SELECT movieid,liked FROM public.movie_feedback WHERE memberid=11) THEN
        RAISE EXCEPTION 'Saved ratings differ from confirmed list';
    END IF;
    IF (SELECT count(*) FROM public.movies)<>v_movie_count OR (SELECT count(*) FROM public.people)<>v_people_count
       OR (SELECT to_jsonb(m) FROM public.movies m WHERE movieid=2921) IS DISTINCT FROM v_preflight->'removed_rating_movie' THEN
        RAISE EXCEPTION 'Catalog movie/person was unexpectedly changed';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_other_after FROM public.movie_feedback f WHERE memberid<>11;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_other_aspects_after FROM public.movie_feedback_aspects a WHERE memberid<>11;
    IF v_other_before IS DISTINCT FROM v_other_after OR v_other_aspects_before IS DISTINCT FROM v_other_aspects_after THEN
        RAISE EXCEPTION 'Other users changed';
    END IF;
    CREATE TEMP TABLE user_aspect_application(payload jsonb) ON COMMIT DROP;
    INSERT INTO user_aspect_application SELECT jsonb_build_object('applied_at',clock_timestamp(),'memberid',11,
        'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=11),
        'aspects',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,aspectid,peopleid) FROM public.movie_feedback_aspects a WHERE memberid=11),
        'before_ratings',v_before_ratings,'before_aspects',v_before_aspects,
        'removed_rating_movieid',2921,'catalog_movie_preserved',true,'other_users_unchanged',true,
        'actor_peopleid',13396,'actor_tmdb_id','1519026','actor_credit_added',v_credit_added,
        'people_count_unchanged',true,'catalog_movie_count',v_movie_count,
        'person_credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY peopleid,credited_as,movieid) FROM public.credits c
            WHERE c.peopleid=13396 OR c.peopleid IN(SELECT peopleid FROM public.credits WHERE movieid=7369 AND credited_as='D')));
    COPY user_aspect_application TO 'E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/application_verification.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$apply_user_aspect_input$;
