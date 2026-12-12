-- Read-only test of the user's actual 28 aspect choices.
DO $test_user_aspect_recommendations$
DECLARE v_before text; v_after text; v_started timestamptz:=clock_timestamp();
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=11)<>20
       OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=11)<>28
       OR EXISTS(SELECT 1 FROM public.movie_feedback_aspects WHERE memberid=11 AND aspectid=5) THEN
        RAISE EXCEPTION 'Expected 20 films with 28 specific choices';
    END IF;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_before FROM public.movie_feedback_aspects a;
    CREATE TEMP TABLE real_aspect_details ON COMMIT DROP AS
        SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(11,100);
    CREATE TEMP TABLE real_aspect_recommendations ON COMMIT DROP AS
        SELECT * FROM p2_similarity_trial20261204.recommend_movies(11,10,100);
    IF (SELECT count(DISTINCT movieid) FROM real_aspect_recommendations)<>10 THEN RAISE EXCEPTION 'Expected 10 distinct films'; END IF;
    IF EXISTS(SELECT 1 FROM real_aspect_recommendations r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=11) THEN
        RAISE EXCEPTION 'Already-rated film recommended';
    END IF;
    IF EXISTS(SELECT 1 FROM real_aspect_details WHERE aspectid IN(3,4) AND abs(contribution)<>0.7)
       OR EXISTS(SELECT 1 FROM real_aspect_details WHERE aspectid=5) THEN RAISE EXCEPTION 'Aspect/person scoring mismatch'; END IF;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_after FROM public.movie_feedback_aspects a;
    IF v_before IS DISTINCT FROM v_after THEN RAISE EXCEPTION 'Preferences changed'; END IF;
    CREATE TEMP TABLE actual_aspect_recommendation_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO actual_aspect_recommendation_export SELECT jsonb_build_object('memberid',11,
        'started_at',v_started,'finished_at',clock_timestamp(),'ratings',20,'choices',28,'preferences_unchanged',true,
        'candidate_count',(SELECT count(*) FROM (SELECT movieid FROM real_aspect_details GROUP BY movieid HAVING bool_or(liked)) c),
        'recommendations',(SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object(
            'tmdb_id',(SELECT external_id FROM public.movie_external_ids e WHERE e.movieid=r.movieid AND e.source='tmdb'),
            'sources',(SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('reference_title',m.title,'aspect_name',a.aspect_name,
                'person_name',p.display_name) ORDER BY abs(d.contribution) DESC,d.feedback_movieid,d.reasonid)
                FROM real_aspect_details d JOIN public.movies m ON m.movieid=d.feedback_movieid
                JOIN public.feedback_aspects a USING(aspectid) LEFT JOIN public.people p USING(peopleid)
                WHERE d.movieid=r.movieid)) ORDER BY rank_no) FROM real_aspect_recommendations r),
        'all_contributions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY feedback_movieid,reasonid,movieid) FROM real_aspect_details d));
    COPY actual_aspect_recommendation_export TO 'E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/recommendation_sql.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$test_user_aspect_recommendations$;
