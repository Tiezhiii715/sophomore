-- Local coursework user, not a PostgreSQL login. Unseen movies are omitted.
DO $trial_feedback$
DECLARE
    v_memberid integer;
    v_new boolean := false;
    v_result jsonb;
BEGIN
    LOCK TABLE public.forum_members IN SHARE ROW EXCLUSIVE MODE;
    SELECT memberid INTO v_memberid FROM public.forum_members WHERE name = 'p2_user_trial_01';
    IF v_memberid IS NULL THEN
        SELECT coalesce(max(memberid), 0) + 1 INTO v_memberid FROM public.forum_members;
        INSERT INTO public.forum_members(memberid, name, registered)
        VALUES (v_memberid, 'p2_user_trial_01', DATE '2026-12-05');
        v_new := true;
    END IF;
    IF NOT v_new AND EXISTS (SELECT 1 FROM public.movie_feedback WHERE memberid = v_memberid) THEN
        RAISE EXCEPTION 'Test user already has feedback; inspect before changing it';
    END IF;
    INSERT INTO public.movie_feedback(memberid, movieid, liked)
    SELECT v_memberid, movieid, liked FROM (VALUES
        (99,true),(207,true),(2344,true),(1430,true),(1495,true),
        (7514,true),(980,true),(7369,true),(10414,true),
        (100,false),(1037,false),(969,false),(2921,false),(1294,false),
        (962,false),(4120,false),(9011,false),(10191,false),(7237,false),
        (10642,false),(10684,false)
    ) AS input(movieid,liked);
    IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_memberid) <> 21
       OR (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_memberid AND liked) <> 9
       OR EXISTS (SELECT 1 FROM public.movie_feedback WHERE memberid=v_memberid AND movieid IN (1216,9002,9082,10641)) THEN
        RAISE EXCEPTION 'Feedback validation failed';
    END IF;
    SELECT jsonb_build_object('member',to_jsonb(u),
        'likes',(SELECT count(*) FROM public.movie_feedback WHERE memberid=v_memberid AND liked),
        'dislikes',(SELECT count(*) FROM public.movie_feedback WHERE memberid=v_memberid AND NOT liked),
        'feedback',(SELECT jsonb_agg(to_jsonb(f) ORDER BY f.movieid) FROM public.movie_feedback f WHERE memberid=v_memberid))
    INTO v_result FROM public.forum_members u WHERE memberid=v_memberid;
    CREATE TEMP TABLE trial_user_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO trial_user_export VALUES (v_result);
    COPY trial_user_export TO 'E:/chatgpt/database/project2/data/task3_user_trial_20261205/saved_feedback_21.csv'
        WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
    RAISE NOTICE 'Saved test user %, 9 likes and 12 dislikes',v_memberid;
END
$trial_feedback$;
