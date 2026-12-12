-- Real constraint/scoring checks use a rolled-back temporary test user.
-- User 11's actual choices remain the original 21 Overall evaluations.
DO $verify_aspect_recommendations$
DECLARE
    v_before text; v_after text; v_choices_before text; v_choices_after text;
    v_users_before text; v_users_after text; v_testuser integer;
    v_actors integer[]; v_director integer; v_reason bigint; v_checks jsonb:='{}'::jsonb;
    v_details jsonb; v_cases jsonb; v_test_snapshot jsonb; v_actual jsonb;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_before FROM public.movie_feedback f;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_choices_before FROM public.movie_feedback_aspects a;
    SELECT md5(string_agg(to_jsonb(u)::text,E'\n' ORDER BY memberid)) INTO v_users_before FROM public.forum_members u;
    SELECT max(memberid)+100 INTO v_testuser FROM public.forum_members;
    SELECT array_agg(peopleid ORDER BY n DESC,peopleid) INTO v_actors FROM (
        SELECT s.peopleid,count(*) AS n FROM public.credits s JOIN public.credits c
            ON c.peopleid=s.peopleid AND c.credited_as='A'
        WHERE s.movieid=980 AND s.credited_as='A'
        GROUP BY s.peopleid HAVING count(*)>1 ORDER BY n DESC,s.peopleid LIMIT 2
    ) a;
    SELECT peopleid INTO STRICT v_director FROM public.credits WHERE movieid=980 AND credited_as='D' ORDER BY peopleid LIMIT 1;
    IF cardinality(v_actors)<>2 THEN RAISE EXCEPTION 'Need two actors with other works'; END IF;
    BEGIN
        INSERT INTO public.forum_members(memberid,name,registered) VALUES(v_testuser,'p2_aspect_verify_local',DATE '2026-12-06');
        INSERT INTO public.movie_feedback(memberid,movieid,liked) VALUES
            (v_testuser,980,false),(v_testuser,99,true),(v_testuser,7514,true),(v_testuser,207,true);
        INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked)
            VALUES(v_testuser,980,4,v_actors[1],true) RETURNING reasonid INTO v_reason;
        CREATE TEMP TABLE first_actor_votes ON COMMIT DROP AS
            SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(v_testuser,100) WHERE reasonid=v_reason;
        IF NOT EXISTS(SELECT 1 FROM first_actor_votes)
           OR EXISTS(SELECT 1 FROM first_actor_votes WHERE contribution<>0.7) THEN RAISE EXCEPTION 'Positive actor must contribute +0.7 despite negative legacy rating'; END IF;
        v_checks:=v_checks||jsonb_build_object('independent_aspect_sign_overrides_legacy_rating',true);

        INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked) VALUES
            (v_testuser,980,4,v_actors[2],false),(v_testuser,980,1,NULL,false),
            (v_testuser,980,3,v_director,false),(v_testuser,7514,2,NULL,true),(v_testuser,99,5,NULL,true);
        CREATE TEMP TABLE full_aspect_votes ON COMMIT DROP AS
            SELECT * FROM p2_similarity_trial20261204.recommendation_contributions(v_testuser,100);
        IF EXISTS(SELECT movieid,contribution FROM first_actor_votes EXCEPT
                  SELECT movieid,contribution FROM full_aspect_votes WHERE reasonid=v_reason)
           OR EXISTS(SELECT movieid,contribution FROM full_aspect_votes WHERE reasonid=v_reason EXCEPT
                  SELECT movieid,contribution FROM first_actor_votes) THEN RAISE EXCEPTION 'Adding aspects diluted an existing contribution'; END IF;
        IF EXISTS(SELECT 1 FROM full_aspect_votes WHERE aspectid IN(3,4) AND abs(contribution)<>0.7)
           OR NOT EXISTS(SELECT 1 FROM full_aspect_votes WHERE aspectid=3 AND contribution=-0.7)
           OR NOT EXISTS(SELECT 1 FROM full_aspect_votes WHERE aspectid=4 AND NOT liked AND contribution=-0.7) THEN
            RAISE EXCEPTION 'Director/actor negative weight mismatch';
        END IF;
        IF EXISTS(SELECT 1 FROM full_aspect_votes WHERE aspectid IN(1,2,5)
            AND magnitude<>(101-neighbor_rank)::numeric/100) THEN RAISE EXCEPTION 'Linear rank vote mismatch'; END IF;
        IF EXISTS(SELECT 1 FROM full_aspect_votes WHERE feedback_movieid=980 AND reasonid IS NULL)
           OR NOT EXISTS(SELECT 1 FROM full_aspect_votes WHERE feedback_movieid=207 AND reasonid IS NULL AND aspectid=5) THEN
            RAISE EXCEPTION 'Legacy fallback must apply only to ratings without aspect rows';
        END IF;
        v_checks:=v_checks||jsonb_build_object('actor_and_director_exact_0_7',true,'additional_aspects_do_not_dilute',true,
            'linear_rank_votes',true,'legacy_rating_not_double_counted',true,'unselected_legacy_rating_defaults_to_overall',true);
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked) VALUES(v_testuser,980,4,v_actors[1],false);
            RAISE EXCEPTION 'Opposite duplicate for same person was accepted';
        EXCEPTION WHEN unique_violation THEN v_checks:=v_checks||jsonb_build_object('opposite_duplicate_rejected_update_required',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,liked) VALUES(v_testuser,980,5,true);
            RAISE EXCEPTION 'Overall mixed with specifics';
        EXCEPTION WHEN check_violation THEN v_checks:=v_checks||jsonb_build_object('overall_exclusive_forward',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,liked) VALUES(v_testuser,99,1,false);
            RAISE EXCEPTION 'Specific mixed with overall';
        EXCEPTION WHEN check_violation THEN v_checks:=v_checks||jsonb_build_object('overall_exclusive_reverse',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,liked) VALUES(v_testuser,7514,1,NULL);
            RAISE EXCEPTION 'Null aspect sign was accepted';
        EXCEPTION WHEN not_null_violation THEN v_checks:=v_checks||jsonb_build_object('aspect_sign_not_null',true); END;

        UPDATE public.movie_feedback_aspects SET liked=false WHERE reasonid=v_reason;
        IF EXISTS(SELECT 1 FROM p2_similarity_trial20261204.recommendation_contributions(v_testuser,100)
            WHERE reasonid=v_reason AND contribution<>-0.7) THEN RAISE EXCEPTION 'Updating opinion did not reverse sign'; END IF;
        UPDATE public.movie_feedback_aspects SET liked=true WHERE reasonid=v_reason;
        v_checks:=v_checks||jsonb_build_object('opinion_change_updates_existing_row',true);
        IF EXISTS(
            WITH t AS (SELECT movieid,sum(contribution) AS score FROM full_aspect_votes GROUP BY movieid)
            SELECT 1 FROM p2_similarity_trial20261204.recommend_movies(v_testuser,10,100) r JOIN t USING(movieid) WHERE r.score<>t.score
        ) THEN RAISE EXCEPTION 'Recommendation must sum all independent contributions'; END IF;
        v_checks:=v_checks||jsonb_build_object('additive_scores_without_normalization',true);

        SELECT jsonb_agg(to_jsonb(d) ORDER BY feedback_movieid,aspectid,reasonid,movieid) INTO v_details FROM full_aspect_votes d;
        SELECT jsonb_build_object('test_memberid',v_testuser,'actor_ids',to_jsonb(v_actors),'director_id',v_director,
            'preferences',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid=v_testuser),
            'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=v_testuser),
            'contributions',v_details,
            'person_credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY peopleid,credited_as,movieid) FROM public.credits c
                WHERE c.peopleid=ANY(v_actors) OR c.peopleid=v_director OR c.movieid=980)) INTO v_test_snapshot;
        RAISE EXCEPTION USING ERRCODE='Z0001',MESSAGE='Rollback synthetic test user and opinions';
    EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
    END;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_after FROM public.movie_feedback f;
    SELECT md5(string_agg(to_jsonb(a)::text,E'\n' ORDER BY reasonid)) INTO v_choices_after FROM public.movie_feedback_aspects a;
    SELECT md5(string_agg(to_jsonb(u)::text,E'\n' ORDER BY memberid)) INTO v_users_after FROM public.forum_members u;
    IF v_before IS DISTINCT FROM v_after OR v_choices_before IS DISTINCT FROM v_choices_after OR v_users_before IS DISTINCT FROM v_users_after THEN
        RAISE EXCEPTION 'Synthetic preferences or user were not fully rolled back';
    END IF;
    v_checks:=v_checks||jsonb_build_object('all_test_data_rolled_back',true,'original_user_data_unchanged',true);
    SELECT jsonb_agg(to_jsonb(x) ORDER BY aspectid,movieid) INTO v_cases FROM (
        SELECT a.aspectid,n.* FROM (VALUES(1,980,NULL::integer),(2,7514,NULL::integer),
            (3,980,v_director),(4,980,v_actors[1]),(5,99,NULL::integer)) a(aspectid,seed,person)
        CROSS JOIN LATERAL p2_similarity_trial20261204.aspect_neighbors(a.seed,a.aspectid,a.person,100) n
    ) x;
    SELECT jsonb_agg(to_jsonb(r) ORDER BY rank_no) INTO v_actual
        FROM p2_similarity_trial20261204.recommend_movies(11,10,100) r;
    IF jsonb_array_length(v_actual)<>10 THEN RAISE EXCEPTION 'Expected 10 real-user recommendations'; END IF;
    CREATE TEMP TABLE aspect_scoring_verification(payload jsonb) ON COMMIT DROP;
    INSERT INTO aspect_scoring_verification SELECT jsonb_build_object('verified_at',clock_timestamp(),
        'checks',v_checks,'synthetic_test',v_test_snapshot,'branch_results',v_cases,
        'real_user_id',11,'real_user_recommendations',v_actual,
        'real_user_preferences',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,reasonid) FROM public.movie_feedback_aspects a WHERE memberid=11),
        'real_user_contributions',(SELECT jsonb_agg(to_jsonb(d) ORDER BY feedback_movieid,reasonid,movieid)
            FROM p2_similarity_trial20261204.recommendation_contributions(11,100) d),
        'rules',jsonb_build_object('neighbor_count',100,'person_weight',0.7,'aggregation','signed sum, no normalization',
            'overall_exclusive',true,'genre_ties','competition rank, retain ties through rank 100','diversity_rerank',false));
    COPY aspect_scoring_verification TO 'E:/chatgpt/database/project2/data/task3_aspect_scoring_20261206/scoring_verification.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$verify_aspect_recommendations$;
