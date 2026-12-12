-- First trial: full catalog, signed sum, equal positive/negative strength.
-- No persistent movie, vector, or feedback data is modified.
DO $recommend_user_trial$
DECLARE
    v_memberid integer := 11;
    v_started timestamptz := clock_timestamp();
    v_candidates integer;
    v_feedback integer;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    SELECT count(*) INTO v_feedback FROM public.movie_feedback WHERE memberid=v_memberid;
    IF v_feedback<>21 THEN RAISE EXCEPTION 'Expected 21 feedback rows'; END IF;
    SELECT count(*) INTO v_candidates FROM p2_similarity_trial20261204.features f
    WHERE NOT EXISTS (SELECT 1 FROM public.movie_feedback b WHERE b.memberid=v_memberid AND b.movieid=f.movieid);

    CREATE TEMP TABLE trial_score_details ON COMMIT DROP AS
    WITH feedback AS (
        SELECT movieid,liked FROM public.movie_feedback WHERE memberid=v_memberid
    ), score_details AS (
        SELECT r.movieid, b.movieid AS feedback_movieid, b.liked,
               r.synopsis_similarity,r.genre_similarity,r.director_similarity,r.similarity,
               CASE WHEN b.liked THEN r.similarity ELSE -r.similarity END AS contribution
        FROM feedback b
        CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies(
            b.movieid,(SELECT count(*)::integer FROM p2_similarity_trial20261204.features)) r
        WHERE NOT EXISTS (SELECT 1 FROM feedback rated WHERE rated.movieid=r.movieid)
    ) SELECT * FROM score_details;

    IF (SELECT count(*) FROM trial_score_details) <> v_candidates*v_feedback THEN
        RAISE EXCEPTION 'Full-catalog scoring did not cover every candidate/feedback pair';
    END IF;
    CREATE TEMP TABLE trial_recommendations ON COMMIT DROP AS
    WITH totals AS (
        SELECT movieid,
            sum(contribution ORDER BY feedback_movieid) AS score,
            sum(similarity ORDER BY feedback_movieid) FILTER (WHERE liked) AS positive_support,
            sum(similarity ORDER BY feedback_movieid) FILTER (WHERE NOT liked) AS negative_penalty
        FROM trial_score_details GROUP BY movieid
    ), ranked AS (
        SELECT row_number() OVER (ORDER BY score DESC,positive_support DESC,movieid ASC)::integer AS rank_no,t.*
        FROM totals t
    )
    SELECT r.*,m.title,m.year_released,
        (SELECT external_id FROM public.movie_external_ids e WHERE e.movieid=r.movieid AND e.source='tmdb') AS tmdb_id,
        (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.similarity DESC,x.feedback_movieid) FROM (
            SELECT d.feedback_movieid,m2.title,d.similarity FROM trial_score_details d
            JOIN public.movies m2 ON m2.movieid=d.feedback_movieid
            WHERE d.movieid=r.movieid AND d.liked ORDER BY d.similarity DESC,d.feedback_movieid LIMIT 3
        ) x) AS strongest_positive_matches,
        (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.similarity DESC,x.feedback_movieid) FROM (
            SELECT d.feedback_movieid,m2.title,d.similarity FROM trial_score_details d
            JOIN public.movies m2 ON m2.movieid=d.feedback_movieid
            WHERE d.movieid=r.movieid AND NOT d.liked ORDER BY d.similarity DESC,d.feedback_movieid LIMIT 3
        ) x) AS strongest_negative_matches
    FROM ranked r JOIN public.movies m USING(movieid) WHERE r.rank_no<=10;

    IF (SELECT count(DISTINCT movieid) FROM trial_recommendations)<>10 THEN
        RAISE EXCEPTION 'Expected 10 distinct recommendations';
    END IF;
    CREATE TEMP TABLE trial_recommendation_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO trial_recommendation_export
    SELECT jsonb_build_object('memberid',v_memberid,'scored_candidates',v_candidates,
        'feedback_count',v_feedback,'pair_count',(SELECT count(*) FROM trial_score_details),
        'method','sum(liked similarity) - sum(disliked similarity); raw similarity; no clipping; no group normalization',
        'weights',jsonb_build_object('synopsis',0.91,'genres',0.04,'directors',0.05),
        'tie_break','score DESC, positive_support DESC, movieid ASC',
        'started_at',v_started,'finished_at',clock_timestamp(),
        'recommendations',(SELECT jsonb_agg(to_jsonb(r) ORDER BY rank_no) FROM trial_recommendations r),
        'top10_contributions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY r.rank_no,d.feedback_movieid)
            FROM trial_score_details d JOIN trial_recommendations r USING(movieid)));
    COPY trial_recommendation_export
    TO 'E:/chatgpt/database/project2/data/task3_user_trial_20261205/recommendation_round1_sql.csv'
    WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$recommend_user_trial$;
