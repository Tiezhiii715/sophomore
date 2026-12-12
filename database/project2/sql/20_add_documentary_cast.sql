-- Verified on-screen documentary participants, using actual IMDb person IDs.
-- A denotes cast participation, including Self; it does not claim acting is their profession.
-- Sources: https://www.currentmotionproductions.com/films/heroine
--          https://pro.imdb.com/title/tt7389366/ (person links checked 2026-12-04)
DO $documentary_cast$
DECLARE v_row record; v_pid integer; v_next integer;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    PERFORM pg_advisory_xact_lock(20261204,2);
    LOCK TABLE public.people,public.credits,public.people_external_ids,public.people_aliases IN SHARE ROW EXCLUSIVE MODE;
    IF (SELECT count(*) FROM public.people)<>22551 OR EXISTS(SELECT 1 FROM public.credits WHERE movieid=8284 AND credited_as='A') THEN
        RAISE EXCEPTION 'Documentary cast preparation no longer matches current state';
    END IF;
    IF NOT EXISTS(SELECT 1 FROM public.movie_external_ids WHERE source='imdb' AND external_id='tt7389366' AND movieid=8284) THEN
        RAISE EXCEPTION 'Documentary identity changed';
    END IF;
    CREATE TABLE p2_before_enrich20261204.people_before_documentary_cast AS TABLE public.people;
    CREATE TABLE p2_before_enrich20261204.credits_before_documentary_cast AS TABLE public.credits;
    CREATE TABLE p2_before_enrich20261204.people_external_ids_before_documentary_cast AS TABLE public.people_external_ids;
    SELECT max(peopleid) INTO v_next FROM public.people;
    FOR v_row IN SELECT * FROM (VALUES
        ('Jan Rader','nm9611089'),('Patricia Keller','nm9484112'),('Necia Freeman','nm9484110')) AS q(name,imdb_id) LOOP
        SELECT peopleid INTO v_pid FROM public.people_external_ids WHERE source='imdb' AND external_id=v_row.imdb_id;
        IF v_pid IS NULL THEN
            IF EXISTS(SELECT 1 FROM public.people WHERE lower(btrim(display_name))=lower(v_row.name)) THEN
                RAISE EXCEPTION 'Same-name person needs review: %',v_row.name;
            END IF;
            v_next:=v_next+1; v_pid:=v_next;
            INSERT INTO public.people(peopleid,first_name,surname,born,died,gender,display_name)
                VALUES(v_pid,NULL,NULL,NULL,NULL,'?',v_row.name);
            INSERT INTO public.people_external_ids VALUES('imdb',v_row.imdb_id,v_pid);
            INSERT INTO public.people_aliases VALUES(v_pid,v_row.name);
        END IF;
        INSERT INTO public.credits VALUES(8284,v_pid,'A');
    END LOOP;
    IF (SELECT count(*) FROM public.credits WHERE movieid=8284 AND credited_as='A')<>3
       OR (SELECT coalesce(array_agg(movieid ORDER BY movieid),ARRAY[]::integer[]) FROM public.movies m
          WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND c.credited_as='A'))<>ARRAY[2498,2601] THEN
        RAISE EXCEPTION 'Final documentary cast coverage check failed';
    END IF;
    CREATE TABLE p2_before_enrich20261204.documentary_cast_sources AS
        SELECT 'https://pro.imdb.com/title/tt7389366/'::text AS movie_source,
          'https://www.currentmotionproductions.com/films/heroine'::text AS production_source,
          'A denotes on-screen cast (Self for this documentary), not a claim of acting profession.'::text AS note,
          clock_timestamp() AS checked_at;
END
$documentary_cast$;
