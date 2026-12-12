-- Migration after 43: independent like/dislike per aspect. No inferred reasons.
DO $add_aspect_liked$
DECLARE v_before text; v_after text; v_rows integer;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    LOCK TABLE public.movie_feedback_aspects IN ACCESS EXCLUSIVE MODE;
    LOCK TABLE public.movie_feedback IN SHARE MODE;
    IF EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public'
        AND table_name='movie_feedback_aspects' AND column_name='liked') THEN
        RAISE EXCEPTION 'Aspect liked column already exists; inspect before rerunning';
    END IF;
    IF EXISTS(SELECT 1 FROM public.movie_feedback_aspects WHERE aspectid<>5) THEN
        RAISE EXCEPTION 'Specific choices exist; their signs must not be inferred from overall ratings';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_before FROM public.movie_feedback f;
    SELECT count(*) INTO v_rows FROM public.movie_feedback_aspects;
    CREATE TEMP TABLE aspect_migration_before ON COMMIT DROP AS SELECT * FROM public.movie_feedback_aspects;
    ALTER TABLE public.movie_feedback_aspects ADD COLUMN liked boolean;
    UPDATE public.movie_feedback_aspects a SET liked=f.liked FROM public.movie_feedback f
        WHERE a.memberid=f.memberid AND a.movieid=f.movieid;
    ALTER TABLE public.movie_feedback_aspects ALTER COLUMN liked SET NOT NULL;
    COMMENT ON COLUMN public.movie_feedback_aspects.liked IS 'Independent like/dislike of this aspect or named person; this is the scoring sign. Changing a view updates the existing unique choice.';
    COMMENT ON TABLE public.movie_feedback_aspects IS 'Scoring preferences with independent signs. Overall (5) is exclusive of specific aspects. movie_feedback is the rating anchor/history; its liked value is not additionally counted when aspect rows exist.';
    IF EXISTS(SELECT reasonid,memberid,movieid,aspectid,peopleid FROM public.movie_feedback_aspects
        EXCEPT SELECT * FROM aspect_migration_before)
       OR (SELECT count(*) FROM public.movie_feedback_aspects)<>v_rows THEN
        RAISE EXCEPTION 'Existing choices changed during migration';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_after FROM public.movie_feedback f;
    IF v_before IS DISTINCT FROM v_after THEN RAISE EXCEPTION 'Original ratings changed'; END IF;
    CREATE TEMP TABLE aspect_liked_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO aspect_liked_export SELECT jsonb_build_object('migrated_at',clock_timestamp(),
        'original_ratings_unchanged',v_before=v_after,'existing_choice_count',v_rows,
        'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY memberid,movieid,reasonid) FROM public.movie_feedback_aspects a),
        'columns',(SELECT jsonb_agg(jsonb_build_object('name',column_name,'type',data_type,'nullable',is_nullable) ORDER BY ordinal_position)
            FROM information_schema.columns WHERE table_schema='public' AND table_name='movie_feedback_aspects'));
    COPY aspect_liked_export TO 'E:/chatgpt/database/project2/data/task3_aspect_scoring_20261206/migration_verification.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$add_aspect_liked$;
