-- Current agreed rule: independent signed contributions; no averaging by choice,
-- film, or positive/negative group size. Person match magnitude is exactly 0.7.
DO $create_aspect_recommendations$
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF to_regprocedure('p2_similarity_trial20261204.aspect_neighbors(integer,integer,integer,integer)') IS NOT NULL THEN
        RAISE EXCEPTION 'Aspect scoring functions already exist; inspect before replacing';
    END IF;
    EXECUTE $ddl$
    CREATE FUNCTION p2_similarity_trial20261204.aspect_neighbors(
        p_movieid integer,p_aspectid integer,p_peopleid integer DEFAULT NULL,p_k integer DEFAULT 100)
    RETURNS TABLE(movieid integer,neighbor_rank integer,similarity double precision,magnitude numeric)
    LANGUAGE plpgsql STABLE AS $body$
    BEGIN
        IF p_k IS NULL OR p_k<1 THEN RAISE EXCEPTION 'Neighbor count must be positive'; END IF;
        IF p_aspectid NOT IN(1,2,3,4,5) OR p_aspectid IS NULL THEN RAISE EXCEPTION 'Unknown aspect'; END IF;
        IF p_aspectid=5 THEN
            RETURN QUERY SELECT r.movieid,r.rank_no,r.similarity,(p_k+1-r.rank_no)::numeric/p_k
                FROM p2_similarity_trial20261204.similar_movies(p_movieid,p_k) r;
        ELSIF p_aspectid=1 THEN
            RETURN QUERY WITH raw AS (
                SELECT f.movieid,greatest(-1::double precision,least(1::double precision,
                    1-(f.embedding_jina OPERATOR(public.<=>) t.embedding_jina))) AS sim
                FROM p2_similarity_trial20261204.features t
                CROSS JOIN p2_similarity_trial20261204.features f
                WHERE t.movieid=p_movieid AND f.movieid<>p_movieid
            ), ranked AS (
                SELECT r.*,row_number() OVER(ORDER BY r.sim DESC,r.movieid)::integer AS rn FROM raw r
            ) SELECT r.movieid,r.rn,r.sim,(p_k+1-r.rn)::numeric/p_k FROM ranked r WHERE r.rn<=p_k;
        ELSIF p_aspectid=2 THEN
            -- Identical genre similarity gets identical rank/points. Boundary
            -- ties are retained, so a genre-only list may contain >p_k films.
            RETURN QUERY WITH raw AS (
                SELECT f.movieid,
                    (SELECT count(*) FROM unnest(f.genreids) g WHERE g=ANY(t.genreids))::double precision
                        /nullif(sqrt(cardinality(f.genreids)::double precision*cardinality(t.genreids)),0) AS sim
                FROM p2_similarity_trial20261204.features t
                CROSS JOIN p2_similarity_trial20261204.features f
                WHERE t.movieid=p_movieid AND f.movieid<>p_movieid
            ), ranked AS (
                SELECT r.*,rank() OVER(ORDER BY r.sim DESC)::integer AS rn FROM raw r WHERE r.sim>0
            ) SELECT r.movieid,r.rn,r.sim,(p_k+1-r.rn)::numeric/p_k FROM ranked r WHERE r.rn<=p_k;
        ELSE
            RETURN QUERY SELECT DISTINCT c.movieid,NULL::integer,1::double precision,0.7::numeric
                FROM public.credits seed JOIN public.credits c
                    ON c.peopleid=seed.peopleid AND c.credited_as=seed.credited_as
                WHERE seed.movieid=p_movieid
                  AND seed.credited_as=CASE WHEN p_aspectid=3 THEN 'D' ELSE 'A' END
                  AND (p_peopleid IS NULL OR seed.peopleid=p_peopleid)
                  AND c.movieid<>p_movieid;
        END IF;
    END
    $body$;
    $ddl$;

    EXECUTE $ddl$
    CREATE FUNCTION p2_similarity_trial20261204.recommendation_contributions(p_memberid integer,p_k integer DEFAULT 100)
    RETURNS TABLE(reasonid bigint,feedback_movieid integer,aspectid integer,peopleid integer,
        liked boolean,movieid integer,neighbor_rank integer,similarity double precision,
        magnitude numeric,contribution numeric)
    LANGUAGE sql STABLE AS $body$
        WITH preferences AS (
            SELECT a.reasonid,a.movieid,a.aspectid,a.peopleid,a.liked
                FROM public.movie_feedback_aspects a WHERE a.memberid=p_memberid
            UNION ALL
            -- Backward compatibility only when this rating has NO aspect rows.
            SELECT NULL::bigint,f.movieid,5,NULL::integer,f.liked FROM public.movie_feedback f
                WHERE f.memberid=p_memberid AND NOT EXISTS (
                    SELECT 1 FROM public.movie_feedback_aspects a
                    WHERE a.memberid=f.memberid AND a.movieid=f.movieid)
        )
        SELECT p.reasonid,p.movieid,p.aspectid,p.peopleid,p.liked,n.movieid,
            n.neighbor_rank,n.similarity,n.magnitude,
            CASE WHEN p.liked THEN n.magnitude ELSE -n.magnitude END
        FROM preferences p
        CROSS JOIN LATERAL p2_similarity_trial20261204.aspect_neighbors(p.movieid,p.aspectid,p.peopleid,p_k) n
        WHERE NOT EXISTS(SELECT 1 FROM public.movie_feedback f WHERE f.memberid=p_memberid AND f.movieid=n.movieid);
    $body$;
    $ddl$;

    EXECUTE $ddl$
    CREATE FUNCTION p2_similarity_trial20261204.recommend_movies(
        p_memberid integer,p_limit integer DEFAULT 10,p_k integer DEFAULT 100)
    RETURNS TABLE(rank_no integer,movieid integer,title text,year_released integer,
        score numeric,positive_support numeric,negative_penalty numeric,
        positive_reasons integer,negative_reasons integer)
    LANGUAGE sql STABLE AS $body$
        WITH details AS MATERIALIZED (
            SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(p_memberid,p_k)
        ), totals AS (
            SELECT d.movieid,sum(d.contribution) AS score,
                coalesce(sum(d.magnitude) FILTER(WHERE d.liked),0) AS positive_support,
                coalesce(sum(d.magnitude) FILTER(WHERE NOT d.liked),0) AS negative_penalty,
                count(*) FILTER(WHERE d.liked)::integer AS positive_reasons,
                count(*) FILTER(WHERE NOT d.liked)::integer AS negative_reasons
            FROM details d GROUP BY d.movieid HAVING count(*) FILTER(WHERE d.liked)>0
        ), ranked AS (
            SELECT row_number() OVER(ORDER BY t.score DESC,t.positive_support DESC,t.movieid)::integer AS rank_no,t.* FROM totals t
        ) SELECT r.rank_no,r.movieid,m.title::text,m.year_released,r.score,r.positive_support,
            r.negative_penalty,r.positive_reasons,r.negative_reasons
        FROM ranked r JOIN public.movies m USING(movieid)
        ORDER BY r.rank_no LIMIT greatest(coalesce(p_limit,0),0);
    $body$;
    $ddl$;
    COMMENT ON FUNCTION p2_similarity_trial20261204.recommend_movies(integer,integer,integer)
        IS 'Independent aspect signs, additive full votes; content/overall top100 linear rank; genre uses equal rank for ties; actor/director match +/-0.7. Overall remains exclusive. No diversity rerank or count normalization.';
END
$create_aspect_recommendations$;
