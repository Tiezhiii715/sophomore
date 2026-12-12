-- Approved one-film addition. Five leading actors + director are imported;
-- this is not a claim that all cast members have been imported.
DO $add_wandering_earth$
DECLARE
    v_plan jsonb; v_movie jsonb; v_vectors jsonb; v_person jsonb; v_alias text;
    v_mid integer; v_pid integer; v_next_pid integer; v_next_title integer;
    v_genres integer[]; v_directors integer[]; v_person_count integer;
    v_features_before text; v_features_after text; v_movies_before text; v_movies_after text;
    v_batch text:='mcr_wandering_earth_2019_20261206';
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    LOCK TABLE public.movies,public.people,public.credits,public.alt_titles,public.movie_external_ids,
        public.people_external_ids,p2_similarity_trial20261204.features IN SHARE ROW EXCLUSIVE MODE;
    v_plan:=pg_read_file('E:/chatgpt/database/project2/data/task3_mcr_20261206/wandering_earth_import_plan.json')::jsonb;
    v_movie:=v_plan->'movie';
    v_vectors:=pg_read_file('E:/chatgpt/database/project2/data/task3_mcr_20261206/wandering_earth_vectors.json')::jsonb;
    IF EXISTS(SELECT 1 FROM public.movie_external_ids WHERE source='tmdb' AND external_id='535167')
       OR EXISTS(SELECT 1 FROM public.movie_external_ids WHERE source='imdb' AND external_id='tt7605074')
       OR EXISTS(SELECT 1 FROM public.movies WHERE year_released=2019 AND (title='流浪地球' OR title ILIKE 'The Wandering Earth')) THEN
        RAISE EXCEPTION 'Movie already exists or conflicting external ID; inspect before importing';
    END IF;
    IF (v_movie->>'id')::integer<>535167 OR v_movie->>'overview' IS DISTINCT FROM v_vectors->>'description'
       OR encode(sha256(convert_to(v_movie->>'overview','UTF8')),'hex')<>v_vectors->>'synopsis_sha256'
       OR (SELECT count(*) FROM public.movies)<>9951 OR (SELECT count(*) FROM p2_similarity_trial20261204.features)<>9951 THEN
        RAISE EXCEPTION 'Source/vector/catalog mismatch';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO v_features_before FROM p2_similarity_trial20261204.features f;
    SELECT md5(string_agg(to_jsonb(m)::text,E'\n' ORDER BY movieid)) INTO v_movies_before FROM public.movies m;
    SELECT count(*) INTO v_person_count FROM public.people;
    SELECT max(movieid)+1 INTO v_mid FROM public.movies;
    SELECT max(peopleid) INTO v_next_pid FROM public.people;
    SELECT max(titleid) INTO v_next_title FROM public.alt_titles;
    CREATE TEMP TABLE new_movie_person_map(external_id integer PRIMARY KEY,peopleid integer NOT NULL) ON COMMIT DROP;
    FOR v_person IN SELECT value FROM jsonb_array_elements(v_plan->'people') LOOP
        SELECT peopleid INTO v_pid FROM public.people_external_ids WHERE source='tmdb' AND external_id=v_person->>'id';
        IF v_pid IS NULL THEN
            v_pid:=(v_person->>'existing_peopleid')::integer;
            IF v_pid IS NULL THEN
                v_next_pid:=v_next_pid+1;v_pid:=v_next_pid;
                INSERT INTO public.people(peopleid,first_name,surname,born,died,gender,display_name)
                    VALUES(v_pid,NULL,NULL,NULL,NULL,'?',v_person->>'name');
            ELSIF NOT EXISTS(SELECT 1 FROM public.people WHERE peopleid=v_pid) THEN
                RAISE EXCEPTION 'Reviewed existing person no longer exists';
            END IF;
            INSERT INTO public.people_external_ids(source,external_id,peopleid) VALUES('tmdb',v_person->>'id',v_pid);
        ELSIF (v_person->>'existing_peopleid') IS NOT NULL AND v_pid<>(v_person->>'existing_peopleid')::integer THEN
            RAISE EXCEPTION 'External ID mapping changed since review';
        END IF;
        INSERT INTO new_movie_person_map VALUES((v_person->>'id')::integer,v_pid);
        FOR v_alias IN SELECT v_person->>'name' UNION SELECT jsonb_array_elements_text(v_person->'aliases') LOOP
            IF btrim(v_alias)<>'' THEN INSERT INTO public.people_aliases VALUES(v_pid,btrim(v_alias)) ON CONFLICT DO NOTHING; END IF;
        END LOOP;
    END LOOP;
    IF (SELECT count(*) FROM public.people)<>v_person_count+2 THEN RAISE EXCEPTION 'Expected exactly two new people after deduplication'; END IF;

    INSERT INTO public.movies(movieid,title,country,year_released,runtime,description)
        VALUES(v_mid,'流浪地球','cn',2019,(v_movie->>'runtime')::integer,v_movie->>'overview');
    INSERT INTO public.movie_external_ids(source,external_id,movieid) VALUES('tmdb','535167',v_mid),('imdb','tt7605074',v_mid);
    INSERT INTO public.import_batches(batch_id,source,expected_movies) VALUES(v_batch,'tmdb',1);
    INSERT INTO public.imported_movies(batch_id,movieid) VALUES(v_batch,v_mid);
    INSERT INTO public.movie_genres(movieid,genreid)
        SELECT v_mid,g.genreid FROM jsonb_array_elements((v_movie->>'genres')::jsonb) s(value)
        JOIN public.genres g ON g.genre_name=s.value->>'name';
    IF (SELECT count(*) FROM public.movie_genres WHERE movieid=v_mid)<>3 THEN RAISE EXCEPTION 'Expected three existing genre labels'; END IF;
    v_next_title:=v_next_title+1;
    INSERT INTO public.alt_titles(titleid,movieid,title) VALUES(v_next_title,v_mid,'The Wandering Earth');
    INSERT INTO public.credits(movieid,peopleid,credited_as)
        SELECT v_mid,p.peopleid,'D' FROM jsonb_array_elements_text(v_plan->'director_ids') d(value)
        JOIN new_movie_person_map p ON p.external_id=d.value::integer;
    INSERT INTO public.credits(movieid,peopleid,credited_as)
        SELECT v_mid,p.peopleid,'A' FROM jsonb_array_elements_text(v_plan->'actor_ids') a(value)
        JOIN new_movie_person_map p ON p.external_id=a.value::integer;
    SELECT array_agg(genreid ORDER BY genreid) INTO v_genres FROM public.movie_genres WHERE movieid=v_mid;
    SELECT array_agg(peopleid ORDER BY peopleid) INTO v_directors FROM public.credits WHERE movieid=v_mid AND credited_as='D';
    INSERT INTO p2_similarity_trial20261204.features(movieid,synopsis_sha256,embedding,genreids,directorids,embedding_jina)
        VALUES(v_mid,v_vectors->>'synopsis_sha256',(v_vectors->>'embedding')::public.vector(384),v_genres,v_directors,
            (v_vectors->>'embedding_jina')::public.vector(768));
    IF EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features WHERE movieid=v_mid AND
        (public.vector_dims(embedding)<>384 OR public.vector_dims(embedding_jina)<>768
         OR abs(1+(embedding OPERATOR(public.<#>) embedding))>0.00001
         OR abs(1+(embedding_jina OPERATOR(public.<#>) embedding_jina))>0.00001)) THEN
        RAISE EXCEPTION 'New vector dimensions/normalization mismatch';
    END IF;
    SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO v_features_after FROM p2_similarity_trial20261204.features f WHERE movieid<>v_mid;
    SELECT md5(string_agg(to_jsonb(m)::text,E'\n' ORDER BY movieid)) INTO v_movies_after FROM public.movies m WHERE movieid<>v_mid;
    IF v_features_before<>v_features_after OR v_movies_before<>v_movies_after
       OR (SELECT count(*) FROM public.movies)<>9952 OR (SELECT count(*) FROM p2_similarity_trial20261204.features)<>9952 THEN
        RAISE EXCEPTION 'Original movies/vectors changed or new coverage incorrect';
    END IF;
    CREATE TEMP TABLE wandering_earth_import_export(payload jsonb) ON COMMIT DROP;
    INSERT INTO wandering_earth_import_export SELECT jsonb_build_object('imported_at',clock_timestamp(),'movieid',v_mid,
        'old_movies_unchanged',true,'old_vectors_unchanged',true,'old_feature_fingerprint',v_features_after,
        'new_people',2,'reused_people',4,'cast_scope',v_plan->>'cast_scope',
        'movie',(SELECT to_jsonb(m)||jsonb_build_object('tmdb_id','535167','aliases',jsonb_build_array('The Wandering Earth'),
            'genreids',to_jsonb(v_genres),'directors',(SELECT jsonb_agg(jsonb_build_object('peopleid',p.peopleid,'name',p.display_name) ORDER BY p.peopleid)
                FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=v_mid AND c.credited_as='D')) FROM public.movies m WHERE movieid=v_mid),
        'feature',(SELECT to_jsonb(f) FROM p2_similarity_trial20261204.features f WHERE movieid=v_mid),
        'credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY credited_as,peopleid) FROM public.credits c WHERE movieid=v_mid),
        'person_map',(SELECT jsonb_agg(to_jsonb(p) ORDER BY external_id) FROM new_movie_person_map p),
        'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),
            'credits',(SELECT count(*) FROM public.credits),'features',(SELECT count(*) FROM p2_similarity_trial20261204.features)));
    COPY wandering_earth_import_export TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/movie_import_verification.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$add_wandering_earth$;
