-- Meaningful constraint and feedback-change checks. All temporary feedback is rolled back.
DO $verify_movie_feedback$
DECLARE
    users integer[]; films integer[]; checks jsonb := '{}'::jsonb; result jsonb;
    bad_user integer := -1; bad_film integer := -1;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    LOCK TABLE public.movie_feedback IN SHARE ROW EXCLUSIVE MODE;
    IF EXISTS(SELECT 1 FROM public.movie_feedback) THEN
        RAISE EXCEPTION 'This initial verification expects the new table to be empty';
    END IF;
    SELECT array_agg(memberid ORDER BY memberid) INTO users FROM
        (SELECT memberid FROM public.forum_members ORDER BY memberid LIMIT 2) s;
    SELECT array_agg(movieid ORDER BY movieid) INTO films FROM
        (SELECT movieid FROM public.movies ORDER BY movieid LIMIT 2) s;
    IF cardinality(users)<>2 OR cardinality(films)<>2 THEN
        RAISE EXCEPTION 'Need two existing users and movies for the many-to-many check';
    END IF;
    WHILE EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=bad_user) LOOP bad_user:=bad_user-1; END LOOP;
    WHILE EXISTS(SELECT 1 FROM public.movies WHERE movieid=bad_film) LOOP bad_film:=bad_film-1; END LOOP;
    BEGIN
        INSERT INTO public.movie_feedback VALUES
            (users[1],films[1],true),(users[1],films[2],false),(users[2],films[1],true);
        IF (SELECT count(*) FROM public.movie_feedback)<>3 THEN RAISE EXCEPTION 'Many-to-many insert failed'; END IF;
        checks := checks || jsonb_build_object('positive_negative_and_many_to_many',true);
        INSERT INTO public.movie_feedback VALUES(users[1],films[1],false)
            ON CONFLICT(memberid,movieid) DO UPDATE SET liked=excluded.liked;
        IF (SELECT count(*) FROM public.movie_feedback)<>3 OR
            (SELECT liked FROM public.movie_feedback WHERE memberid=users[1] AND movieid=films[1]) IS DISTINCT FROM false THEN
            RAISE EXCEPTION 'Changing preference must update the existing pair';
        END IF;
        checks := checks || jsonb_build_object('preference_change_without_duplicate',true);
        BEGIN
            INSERT INTO public.movie_feedback VALUES(users[1],films[1],true);
            RAISE EXCEPTION 'Duplicate pair was accepted';
        EXCEPTION WHEN unique_violation THEN checks:=checks || jsonb_build_object('duplicate_pair_rejected',true);
        END;
        BEGIN
            INSERT INTO public.movie_feedback VALUES(bad_user,films[1],true);
            RAISE EXCEPTION 'Unknown user was accepted';
        EXCEPTION WHEN foreign_key_violation THEN checks:=checks || jsonb_build_object('unknown_user_rejected',true);
        END;
        BEGIN
            INSERT INTO public.movie_feedback VALUES(users[1],bad_film,false);
            RAISE EXCEPTION 'Unknown movie was accepted';
        EXCEPTION WHEN foreign_key_violation THEN checks:=checks || jsonb_build_object('unknown_movie_rejected',true);
        END;
        BEGIN
            INSERT INTO public.movie_feedback VALUES(users[2],films[2],NULL);
            RAISE EXCEPTION 'NULL preference was accepted';
        EXCEPTION WHEN not_null_violation THEN checks:=checks || jsonb_build_object('null_preference_rejected',true);
        END;
        RAISE EXCEPTION USING ERRCODE='Z0001',MESSAGE='Roll back all temporary feedback';
    EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
    END;
    IF EXISTS(SELECT 1 FROM public.movie_feedback) THEN RAISE EXCEPTION 'Temporary feedback was not rolled back'; END IF;
    checks := checks || jsonb_build_object('temporary_feedback_rolled_back',true);
    result := jsonb_build_object('verified_at',clock_timestamp(),'database',current_database(),
        'table','public.movie_feedback','checks',checks,
        'columns',(SELECT jsonb_agg(jsonb_build_object('name',column_name,'type',data_type,'nullable',is_nullable,'default',column_default) ORDER BY ordinal_position)
            FROM information_schema.columns WHERE table_schema='public' AND table_name='movie_feedback'),
        'constraints',(SELECT jsonb_agg(jsonb_build_object('name',conname,'definition',pg_get_constraintdef(oid)) ORDER BY conname)
            FROM pg_constraint WHERE conrelid='public.movie_feedback'::regclass),
        'feedback_rows',(SELECT count(*) FROM public.movie_feedback),
        'users',(SELECT count(*) FROM public.forum_members),'movies',(SELECT count(*) FROM public.movies));
    EXECUTE format('COPY (SELECT %L::jsonb AS verification) TO %L WITH (FORMAT csv,HEADER true,ENCODING ''UTF8'')',
        result::text,'E:/chatgpt/database/project2/data/movie_feedback_verification.csv');
END
$verify_movie_feedback$;
