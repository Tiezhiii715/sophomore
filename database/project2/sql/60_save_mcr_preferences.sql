DO $save_mcr_preferences$
DECLARE v_input jsonb;v_other_before text;v_other_after text;v_aspects_before text;v_aspects_after text;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    v_input:=pg_read_file('E:/chatgpt/database/project2/data/task3_mcr_20261206/confirmed_input.json')::jsonb;
    IF NOT EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=12 AND name='mcr') THEN RAISE EXCEPTION 'Unexpected user'; END IF;
    IF EXISTS(SELECT 1 FROM public.movie_feedback WHERE memberid=12)
       OR EXISTS(SELECT 1 FROM public.movie_feedback_aspects WHERE memberid=12) THEN RAISE EXCEPTION 'mcr already has feedback; do not overwrite'; END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_other_before FROM public.movie_feedback f WHERE memberid<>12;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_aspects_before FROM public.movie_feedback_aspects a WHERE memberid<>12;
    CREATE TEMP TABLE mcr_expected_films ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(v_input->'movies') AS r(sample_no integer,movieid integer,tmdb_id text,year integer,liked boolean);
    CREATE TEMP TABLE mcr_expected_aspects ON COMMIT DROP AS
        SELECT * FROM jsonb_to_recordset(v_input->'normalized_choices') AS r(movieid integer,aspectid integer,peopleid integer,liked boolean);
    IF (SELECT count(*) FROM mcr_expected_films)<>8 OR (SELECT count(*) FROM mcr_expected_aspects)<>12
       OR EXISTS(SELECT 1 FROM mcr_expected_films f WHERE f.liked IS DISTINCT FROM true
            OR NOT EXISTS(SELECT 1 FROM public.movies m JOIN public.movie_external_ids e USING(movieid)
                WHERE m.movieid=f.movieid AND m.year_released=f.year AND e.source='tmdb' AND e.external_id=f.tmdb_id)) THEN
        RAISE EXCEPTION 'Input movie identity mismatch';
    END IF;
    INSERT INTO public.movie_feedback(memberid,movieid,liked) SELECT 12,movieid,true FROM mcr_expected_films;
    INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked)
        SELECT 12,movieid,aspectid,peopleid,liked FROM mcr_expected_aspects;
    IF EXISTS(SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=12
        EXCEPT SELECT movieid,aspectid,peopleid,liked FROM mcr_expected_aspects)
       OR EXISTS(SELECT movieid,aspectid,peopleid,liked FROM mcr_expected_aspects
        EXCEPT SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=12)
       OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=12)<>12 THEN
        RAISE EXCEPTION 'Saved mcr choices differ';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_other_after FROM public.movie_feedback f WHERE memberid<>12;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_aspects_after FROM public.movie_feedback_aspects a WHERE memberid<>12;
    IF v_other_before IS DISTINCT FROM v_other_after OR v_aspects_before IS DISTINCT FROM v_aspects_after THEN RAISE EXCEPTION 'Other users changed'; END IF;
    CREATE TEMP TABLE mcr_saved_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO mcr_saved_export SELECT jsonb_build_object('saved_at',clock_timestamp(),'memberid',12,'user_name','mcr','other_users_unchanged',true,
        'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=12),
        'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,aspectid) FROM public.movie_feedback_aspects a WHERE memberid=12),
        'person_credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY peopleid,credited_as,movieid) FROM public.credits c WHERE c.credited_as='A'
            AND c.peopleid IN(SELECT peopleid FROM public.credits WHERE movieid IN(239,95) AND credited_as='A')));
    COPY mcr_saved_export TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/saved_preferences.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$save_mcr_preferences$;
