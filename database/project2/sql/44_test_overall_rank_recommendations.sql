-- Round 2: the user's unspecified reasons default to Overall.
-- Top100 per rated seed BEFORE excluding other rated films; no diversity rerank.
-- Rank points 100..1 are averaged separately over all positive/negative ratings.
-- Specific-aspect ranking will be tested after the user supplies those choices.
DO $rank_recommendation_trial$
DECLARE
    v_memberid integer := 11;
    v_k integer := 100;
    v_pos integer; v_neg integer; v_before text; v_after text;
    v_started timestamptz := clock_timestamp();
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF EXISTS(SELECT 1 FROM public.movie_feedback_aspects WHERE memberid=v_memberid AND aspectid<>5) THEN
        RAISE EXCEPTION 'This trial implements Overall only; use aspect-specific scoring for specific choices';
    END IF;
    IF (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_memberid AND aspectid=5)<>21 THEN
        RAISE EXCEPTION 'Expected 21 Overall selections';
    END IF;
    SELECT count(*) FILTER(WHERE liked),count(*) FILTER(WHERE NOT liked) INTO v_pos,v_neg
        FROM public.movie_feedback WHERE memberid=v_memberid;
    IF v_pos<>9 OR v_neg<>12 THEN RAISE EXCEPTION 'Trial feedback changed'; END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_before FROM public.movie_feedback f;

    CREATE TEMP TABLE rank_trial_neighbors ON COMMIT DROP AS
    WITH feedback AS (
        SELECT f.movieid,f.liked FROM public.movie_feedback f
        JOIN public.movie_feedback_aspects a USING(memberid,movieid)
        WHERE f.memberid=v_memberid AND a.aspectid=5
    )
    SELECT f.movieid AS feedback_movieid,f.liked,r.rank_no,r.movieid,
        r.similarity,(v_k+1-r.rank_no)::integer AS rank_points
    FROM feedback f
    CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies(f.movieid,v_k) r;
    IF (SELECT count(*) FROM rank_trial_neighbors)<>(v_pos+v_neg)*v_k THEN
        RAISE EXCEPTION 'Missing seed neighbors';
    END IF;

    CREATE TEMP TABLE rank_trial_totals ON COMMIT DROP AS
    WITH candidates AS (
        SELECT DISTINCT n.movieid FROM rank_trial_neighbors n
        WHERE n.liked AND NOT EXISTS (
            SELECT 1 FROM public.movie_feedback f WHERE f.memberid=v_memberid AND f.movieid=n.movieid
        )
    ), sums AS (
        SELECT c.movieid,
            coalesce(sum(n.rank_points) FILTER(WHERE n.liked),0)::bigint AS positive_points,
            coalesce(sum(n.rank_points) FILTER(WHERE NOT n.liked),0)::bigint AS negative_points,
            count(*) FILTER(WHERE n.liked)::integer AS positive_matches,
            count(*) FILTER(WHERE NOT n.liked)::integer AS negative_matches
        FROM candidates c JOIN rank_trial_neighbors n USING(movieid) GROUP BY c.movieid
    )
    SELECT *,positive_points*v_neg-negative_points*v_pos AS score_numerator,
        positive_points::double precision/(v_k*v_pos) AS positive_support,
        negative_points::double precision/(v_k*v_neg) AS negative_penalty,
        (positive_points*v_neg-negative_points*v_pos)::double precision/(v_k*v_pos*v_neg) AS score
    FROM sums;

    CREATE TEMP TABLE rank_trial_top10 ON COMMIT DROP AS
    WITH ranked AS (
        SELECT row_number() OVER(ORDER BY score_numerator DESC,positive_points DESC,movieid ASC)::integer AS rank_no,t.*
        FROM rank_trial_totals t
    )
    SELECT r.*,m.title,m.year_released,
        (SELECT external_id FROM public.movie_external_ids e WHERE e.movieid=r.movieid AND e.source='tmdb') AS tmdb_id,
        (SELECT jsonb_agg(to_jsonb(x) ORDER BY rank_points DESC,feedback_movieid) FROM (
            SELECT n.feedback_movieid,m2.title,n.rank_no AS seed_neighbor_rank,n.rank_points,n.similarity
            FROM rank_trial_neighbors n JOIN public.movies m2 ON m2.movieid=n.feedback_movieid
            WHERE n.movieid=r.movieid AND n.liked ORDER BY n.rank_points DESC,n.feedback_movieid
        ) x) AS positive_sources,
        (SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY rank_points DESC,feedback_movieid),'[]'::jsonb) FROM (
            SELECT n.feedback_movieid,m2.title,n.rank_no AS seed_neighbor_rank,n.rank_points,n.similarity
            FROM rank_trial_neighbors n JOIN public.movies m2 ON m2.movieid=n.feedback_movieid
            WHERE n.movieid=r.movieid AND NOT n.liked ORDER BY n.rank_points DESC,n.feedback_movieid
        ) x) AS negative_sources
    FROM ranked r JOIN public.movies m USING(movieid) WHERE r.rank_no<=10;

    IF (SELECT count(DISTINCT movieid) FROM rank_trial_top10)<>10 THEN RAISE EXCEPTION 'Expected 10 distinct recommendations'; END IF;
    IF EXISTS(SELECT 1 FROM rank_trial_top10 r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=v_memberid) THEN
        RAISE EXCEPTION 'Rated movie recommended';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_after FROM public.movie_feedback f;
    IF v_before IS DISTINCT FROM v_after THEN RAISE EXCEPTION 'Ratings changed during read-only trial'; END IF;
    CREATE TEMP TABLE rank_trial_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO rank_trial_export
    SELECT jsonb_build_object('memberid',v_memberid,'started_at',v_started,'finished_at',clock_timestamp(),
        'aspect','Overall (default, not inferred specific preference)','k',v_k,'likes',v_pos,'dislikes',v_neg,
        'score_method','sum(positive rank points)/(100*9) - sum(negative rank points)/(100*12); no half-strength penalty',
        'seed_similarity_weights',jsonb_build_object('synopsis',0.91,'genres',0.04,'directors',0.05),
        'rank_points','101 - seed_neighbor_rank, rank 1..100; 0 outside top100',
        'tie_break','exact integer score_numerator DESC, positive_points DESC, movieid ASC',
        'diversity_rerank',false,'original_feedback_unchanged',v_before=v_after,
        'candidate_count',(SELECT count(*) FROM rank_trial_totals),
        'recommendations',(SELECT jsonb_agg(to_jsonb(r) ORDER BY rank_no) FROM rank_trial_top10 r),
        'neighbors',(SELECT jsonb_agg(to_jsonb(n) ORDER BY feedback_movieid,rank_no) FROM rank_trial_neighbors n));
    COPY rank_trial_export TO 'E:/chatgpt/database/project2/data/task3_user_trial_20261206/recommendation_round2_sql.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$rank_recommendation_trial$;
