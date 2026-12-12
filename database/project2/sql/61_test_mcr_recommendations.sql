DO $test_mcr_recommendations$
DECLARE v_started timestamptz:=clock_timestamp();
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=12)<>8
       OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=12)<>12
       OR EXISTS(SELECT 1 FROM public.movie_feedback_aspects WHERE memberid=12 AND NOT liked) THEN
        RAISE EXCEPTION 'mcr input differs from eight positive ratings/twelve choices';
    END IF;
    CREATE TEMP TABLE mcr_score_details ON COMMIT DROP AS
        SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(12,100);
    CREATE TEMP TABLE mcr_top10 ON COMMIT DROP AS
        SELECT * FROM p2_similarity_trial20261204.recommend_movies(12,10,100);
    IF (SELECT count(DISTINCT movieid) FROM mcr_top10)<>10
       OR EXISTS(SELECT 1 FROM mcr_top10 r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=12) THEN
        RAISE EXCEPTION 'Invalid distinct/unrated recommendation list';
    END IF;
    CREATE TEMP TABLE mcr_recommendation_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO mcr_recommendation_export SELECT jsonb_build_object('memberid',12,'user_name','mcr',
        'started_at',v_started,'finished_at',clock_timestamp(),'movies',8,'choices',12,'negative_choices',0,
        'candidate_count',(SELECT count(DISTINCT movieid) FROM mcr_score_details),
        'recommendations',(SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object(
            'tmdb_id',(SELECT external_id FROM public.movie_external_ids e WHERE e.source='tmdb' AND e.movieid=r.movieid),
            'sources',(SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('reference_title',m.title,'aspect_name',a.aspect_name)
                ORDER BY d.contribution DESC,d.feedback_movieid,d.reasonid)
                FROM mcr_score_details d JOIN public.movies m ON m.movieid=d.feedback_movieid
                JOIN public.feedback_aspects a USING(aspectid) WHERE d.movieid=r.movieid)) ORDER BY rank_no) FROM mcr_top10 r),
        'all_contributions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY feedback_movieid,reasonid,movieid) FROM mcr_score_details d));
    COPY mcr_recommendation_export TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/recommendation_sql.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$test_mcr_recommendations$;
