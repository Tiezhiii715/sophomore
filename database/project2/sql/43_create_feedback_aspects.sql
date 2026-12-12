-- Approved schema: aspect dictionary + one combined association table.
-- The original 21 ratings are unchanged; unspecified aspects default to Overall.
DO $create_feedback_aspects$
DECLARE
    v_before text; v_after text; v_checks jsonb := '{}'::jsonb;
    v_people integer[]; v_missing_person integer; v_result jsonb;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF current_setting('server_version_num')::integer<150000 THEN RAISE EXCEPTION 'Requires PostgreSQL 15+ for NULLS NOT DISTINCT'; END IF;
    IF to_regclass('public.feedback_aspects') IS NOT NULL OR to_regclass('public.movie_feedback_aspects') IS NOT NULL THEN
        RAISE EXCEPTION 'Aspect tables already exist; inspect before changing them';
    END IF;
    LOCK TABLE public.movie_feedback IN SHARE MODE;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_before FROM public.movie_feedback f;
    IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=11)<>21 THEN RAISE EXCEPTION 'Expected user 11 with 21 ratings'; END IF;

    CREATE TABLE public.feedback_aspects (
        aspectid integer PRIMARY KEY,
        aspect_name varchar(20) NOT NULL UNIQUE
    );
    INSERT INTO public.feedback_aspects VALUES
        (1,'内容／简介'),(2,'题材'),(3,'导演'),(4,'演员'),(5,'整体');
    CREATE TABLE public.movie_feedback_aspects (
        reasonid bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        memberid integer NOT NULL,
        movieid integer NOT NULL,
        aspectid integer NOT NULL,
        peopleid integer,
        CONSTRAINT feedback_aspect_rating_fk FOREIGN KEY(memberid,movieid)
            REFERENCES public.movie_feedback(memberid,movieid),
        CONSTRAINT feedback_aspect_kind_fk FOREIGN KEY(aspectid)
            REFERENCES public.feedback_aspects(aspectid),
        CONSTRAINT feedback_aspect_person_fk FOREIGN KEY(peopleid)
            REFERENCES public.people(peopleid),
        CONSTRAINT feedback_aspect_person_scope CHECK(peopleid IS NULL OR aspectid IN (3,4)),
        CONSTRAINT feedback_aspect_choice_unique UNIQUE NULLS NOT DISTINCT(memberid,movieid,aspectid,peopleid)
    );
    COMMENT ON TABLE public.movie_feedback_aspects IS 'Optional aspects of an existing like/dislike rating; aspect 5 Overall is exclusive of specific aspects. No free-text detail field.';
    COMMENT ON COLUMN public.movie_feedback_aspects.peopleid IS 'Optional named director/actor. NULL for content, genre and Overall; NULL for director/actor means the film participants in that role as a whole.';

    EXECUTE $ddl$
    CREATE FUNCTION public.check_movie_feedback_aspect() RETURNS trigger
    LANGUAGE plpgsql AS $body$
    BEGIN
        PERFORM pg_advisory_xact_lock(NEW.memberid,NEW.movieid);
        IF EXISTS (
            SELECT 1 FROM public.movie_feedback_aspects a
            WHERE a.memberid=NEW.memberid AND a.movieid=NEW.movieid
              AND a.reasonid<>NEW.reasonid
              AND ((NEW.aspectid=5 AND a.aspectid<>5) OR (NEW.aspectid<>5 AND a.aspectid=5))
        ) THEN
            RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Overall and specific aspects cannot be selected together';
        END IF;
        IF NEW.peopleid IS NOT NULL AND NEW.aspectid IN (3,4)
           AND EXISTS(SELECT 1 FROM public.people p WHERE p.peopleid=NEW.peopleid)
           AND NOT EXISTS (
               SELECT 1 FROM public.credits c WHERE c.movieid=NEW.movieid AND c.peopleid=NEW.peopleid
               AND c.credited_as=CASE WHEN NEW.aspectid=3 THEN 'D' ELSE 'A' END
           ) THEN
            RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Selected person must be credited in the chosen role for this film';
        END IF;
        RETURN NEW;
    END
    $body$;
    $ddl$;
    CREATE TRIGGER check_feedback_aspect_before_write
        BEFORE INSERT OR UPDATE ON public.movie_feedback_aspects
        FOR EACH ROW EXECUTE FUNCTION public.check_movie_feedback_aspect();

    -- Constraint checks run in a subtransaction; no invented preference survives.
    SELECT array_agg(peopleid ORDER BY peopleid) INTO v_people FROM
        (SELECT peopleid FROM public.credits WHERE movieid=980 AND credited_as='A' ORDER BY peopleid LIMIT 2) p;
    SELECT max(peopleid)+1 INTO v_missing_person FROM public.people;
    IF cardinality(v_people)<>2 THEN RAISE EXCEPTION 'Need two actors for the multi-person check'; END IF;
    BEGIN
        INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid) VALUES
            (11,980,4,v_people[1]),(11,980,4,v_people[2]),(11,99,1,NULL),(11,99,2,NULL);
        v_checks:=v_checks||jsonb_build_object('multiple_people_and_multiple_aspects_allowed',true);
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid) VALUES(11,99,1,NULL);
            RAISE EXCEPTION 'Duplicate NULL-person choice was accepted';
        EXCEPTION WHEN unique_violation THEN v_checks:=v_checks||jsonb_build_object('duplicate_null_choice_rejected',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid) VALUES(11,980,4,v_people[1]);
            RAISE EXCEPTION 'Duplicate named-person choice was accepted';
        EXCEPTION WHEN unique_violation THEN v_checks:=v_checks||jsonb_build_object('duplicate_person_choice_rejected',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid) VALUES(11,99,1,v_people[1]);
            RAISE EXCEPTION 'Content aspect accepted a person';
        EXCEPTION WHEN check_violation THEN v_checks:=v_checks||jsonb_build_object('person_only_for_actor_director',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid) VALUES(11,99,5);
            RAISE EXCEPTION 'Overall mixed with specific aspects';
        EXCEPTION WHEN check_violation THEN v_checks:=v_checks||jsonb_build_object('overall_exclusive',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid) VALUES(11,1216,1);
            RAISE EXCEPTION 'Aspect without a movie rating accepted';
        EXCEPTION WHEN foreign_key_violation THEN v_checks:=v_checks||jsonb_build_object('rating_fk_checked',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid) VALUES(11,99,999);
            RAISE EXCEPTION 'Unknown aspect accepted';
        EXCEPTION WHEN foreign_key_violation THEN v_checks:=v_checks||jsonb_build_object('aspect_fk_checked',true); END;
        BEGIN
            INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid) VALUES(11,980,4,v_missing_person);
            RAISE EXCEPTION 'Unknown person accepted';
        EXCEPTION WHEN foreign_key_violation THEN v_checks:=v_checks||jsonb_build_object('person_fk_checked',true); END;
        RAISE EXCEPTION USING ERRCODE='Z0001',MESSAGE='Rollback temporary aspect selections';
    EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
    END;
    IF EXISTS(SELECT 1 FROM public.movie_feedback_aspects) THEN RAISE EXCEPTION 'Temporary preferences remain'; END IF;

    INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid)
        SELECT memberid,movieid,5 FROM public.movie_feedback WHERE memberid=11;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY memberid,movieid)) INTO v_after FROM public.movie_feedback f;
    IF v_before IS DISTINCT FROM v_after THEN RAISE EXCEPTION 'Original ratings changed'; END IF;
    v_result:=jsonb_build_object('database',current_database(),'created_at',clock_timestamp(),
        'checks',v_checks,'original_ratings_unchanged',v_before=v_after,
        'default_aspect_assumption','The user provided only like/dislike; all 21 ratings default to Overall, with no inferred reasons.',
        'aspects',(SELECT jsonb_agg(to_jsonb(a) ORDER BY aspectid) FROM public.feedback_aspects a),
        'user_aspects',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid) FROM public.movie_feedback_aspects a WHERE memberid=11),
        'constraints',(SELECT jsonb_agg(jsonb_build_object('name',conname,'definition',pg_get_constraintdef(oid)) ORDER BY conname)
            FROM pg_constraint WHERE conrelid='public.movie_feedback_aspects'::regclass));
    CREATE TEMP TABLE feedback_aspect_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO feedback_aspect_export VALUES(v_result);
    COPY feedback_aspect_export TO 'E:/chatgpt/database/project2/data/task3_feedback_aspects_20261206/creation_verification.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$create_feedback_aspects$;
