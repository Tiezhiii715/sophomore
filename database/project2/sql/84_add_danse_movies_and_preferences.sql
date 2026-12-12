-- danse: five missing films and the new user's complete 18-film preference profile.
DO $add_danse_movies$
DECLARE
 v_plan jsonb;v_vecs jsonb;v_m jsonb;v_v jsonb;v_p jsonb;v_alias text;
 v_mid int;v_pid int;v_np int;v_nt int;v_genres int[];v_directors int[];
 v_pref jsonb;v_uid int;v_users_before jsonb;v_users_after jsonb;
 v_oldmovies text;v_oldfeatures text;v_oldpeople int;v_batch text:='danse_five_movies_20261210';
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 IF EXISTS(SELECT 1 FROM public.forum_members WHERE name='danse') THEN RAISE EXCEPTION 'danse already exists; inspect before rerunning'; END IF;
 LOCK TABLE public.forum_members,public.movie_feedback,public.movie_feedback_aspects IN SHARE ROW EXCLUSIVE MODE;
 v_pref:=pg_read_file('E:/chatgpt/database/project2/data/task3_danse_20261210/preference_plan.json')::jsonb;
 SELECT jsonb_build_object('users',(SELECT jsonb_agg(to_jsonb(u) ORDER BY memberid) FROM public.forum_members u),'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a)) INTO v_users_before;
 LOCK TABLE public.movies,public.people,public.credits,public.alt_titles,public.movie_external_ids,public.people_external_ids,p2_similarity_trial20261204.features IN SHARE ROW EXCLUSIVE MODE;
 v_plan:=pg_read_file('E:/chatgpt/database/project2/data/task3_danse_20261210/addition_import_plan.json')::jsonb;
 v_vecs:=pg_read_file('E:/chatgpt/database/project2/data/task3_danse_20261210/addition_vectors.json')::jsonb;
 IF (SELECT count(*) FROM public.movies)<>9966 OR (SELECT count(*) FROM p2_similarity_trial20261204.features)<>9966 THEN RAISE EXCEPTION 'Catalog changed'; END IF;
 SELECT md5(string_agg(to_jsonb(m)::text,E'\n' ORDER BY movieid)) INTO v_oldmovies FROM public.movies m;
 SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) INTO v_oldfeatures FROM p2_similarity_trial20261204.features f;
 SELECT count(*),max(peopleid) INTO v_oldpeople,v_np FROM public.people;
 SELECT max(titleid) INTO v_nt FROM public.alt_titles;
 CREATE TEMP TABLE danse_person_map(external_id int PRIMARY KEY,peopleid int NOT NULL) ON COMMIT DROP;
 CREATE TEMP TABLE danse_added_movies(movieid int PRIMARY KEY,tmdb_id int) ON COMMIT DROP;
 FOR v_p IN SELECT value FROM jsonb_array_elements(v_plan->'people') LOOP
  SELECT peopleid INTO v_pid FROM public.people_external_ids WHERE source='tmdb' AND external_id=v_p->>'id';
  IF v_pid IS NOT NULL AND v_pid IS DISTINCT FROM (v_p->>'existing_peopleid')::int THEN RAISE EXCEPTION 'Person mapping changed'; END IF;
  IF v_pid IS NULL THEN
   v_pid:=(v_p->>'existing_peopleid')::int;
   IF v_pid IS NULL THEN
    v_np:=v_np+1;v_pid:=v_np;
    INSERT INTO public.people(peopleid,first_name,surname,born,died,gender,display_name) VALUES(v_pid,NULL,NULL,NULL,NULL,'?',v_p->>'name');
   ELSIF NOT EXISTS(SELECT 1 FROM public.people WHERE peopleid=v_pid) THEN RAISE EXCEPTION 'Reviewed person missing'; END IF;
   INSERT INTO public.people_external_ids(source,external_id,peopleid) VALUES('tmdb',v_p->>'id',v_pid);
  END IF;
  INSERT INTO danse_person_map VALUES((v_p->>'id')::int,v_pid);
  FOR v_alias IN SELECT v_p->>'name' UNION SELECT jsonb_array_elements_text(v_p->'aliases') LOOP
   IF btrim(v_alias)<>'' THEN INSERT INTO public.people_aliases VALUES(v_pid,btrim(v_alias)) ON CONFLICT DO NOTHING; END IF;
  END LOOP;
 END LOOP;
 IF (SELECT count(*) FROM public.people)<>v_oldpeople+(v_plan->>'new_people')::int THEN RAISE EXCEPTION 'Unexpected new person count'; END IF;
 INSERT INTO public.import_batches(batch_id,source,expected_movies) VALUES(v_batch,'tmdb',5);
 FOR v_m IN SELECT value FROM jsonb_array_elements(v_plan->'movies') LOOP
  SELECT value INTO STRICT v_v FROM jsonb_array_elements(v_vecs->'movies') WHERE value->>'tmdb_id'=v_m->>'id';
  IF v_m->>'overview' IS DISTINCT FROM v_v->>'description' OR encode(sha256(convert_to(v_m->>'overview','UTF8')),'hex')<>v_v->>'synopsis_sha256' THEN RAISE EXCEPTION 'Description/vector mismatch'; END IF;
  IF EXISTS(SELECT 1 FROM public.movie_external_ids WHERE (source='tmdb' AND external_id=v_m->>'id') OR (source='imdb' AND external_id=v_m->>'imdb_id'))
   OR EXISTS(SELECT 1 FROM public.movies m WHERE m.year_released=(v_m->>'year')::int AND (lower(m.title) IN(lower(v_m->>'title'),lower(v_m->>'original_title'),lower(v_m->>'chinese_title'))
    OR EXISTS(SELECT 1 FROM public.alt_titles a WHERE a.movieid=m.movieid AND lower(a.title) IN(lower(v_m->>'title'),lower(v_m->>'original_title'),lower(v_m->>'chinese_title'))))) THEN RAISE EXCEPTION 'Film identity conflict: %',v_m->>'id'; END IF;
  SELECT max(movieid)+1 INTO v_mid FROM public.movies;
  INSERT INTO public.movies(movieid,title,country,year_released,runtime,description) VALUES(v_mid,v_m->>'chinese_title',v_m->>'country',(v_m->>'year')::int,(v_m->>'runtime')::int,v_m->>'overview');
  INSERT INTO public.movie_external_ids(source,external_id,movieid) VALUES('tmdb',v_m->>'id',v_mid);
  IF nullif(v_m->>'imdb_id','') IS NOT NULL THEN INSERT INTO public.movie_external_ids(source,external_id,movieid) VALUES('imdb',v_m->>'imdb_id',v_mid); END IF;
  INSERT INTO public.imported_movies(batch_id,movieid) VALUES(v_batch,v_mid);
  INSERT INTO danse_added_movies VALUES(v_mid,(v_m->>'id')::int);
  FOR v_alias IN SELECT DISTINCT n FROM unnest(ARRAY[v_m->>'title',v_m->>'original_title']) n WHERE n<>v_m->>'chinese_title' LOOP
   v_nt:=v_nt+1;INSERT INTO public.alt_titles(titleid,movieid,title) VALUES(v_nt,v_mid,v_alias);
  END LOOP;
  INSERT INTO public.movie_genres(movieid,genreid) SELECT v_mid,g.genreid FROM jsonb_array_elements((v_m->>'genres')::jsonb) j JOIN public.genres g ON g.genre_name=j.value->>'name';
  IF (SELECT count(*) FROM public.movie_genres WHERE movieid=v_mid)<>jsonb_array_length((v_m->>'genres')::jsonb) THEN RAISE EXCEPTION 'Genre mismatch'; END IF;
  INSERT INTO public.credits(movieid,peopleid,credited_as) SELECT v_mid,p.peopleid,'D' FROM jsonb_array_elements_text(v_m->'director_ids') j JOIN danse_person_map p ON p.external_id=j.value::int;
  INSERT INTO public.credits(movieid,peopleid,credited_as) SELECT v_mid,p.peopleid,'A' FROM jsonb_array_elements_text(v_m->'actor_ids') j JOIN danse_person_map p ON p.external_id=j.value::int;
  SELECT array_agg(genreid ORDER BY genreid) INTO v_genres FROM public.movie_genres WHERE movieid=v_mid;
  SELECT array_agg(peopleid ORDER BY peopleid) INTO v_directors FROM public.credits WHERE movieid=v_mid AND credited_as='D';
  INSERT INTO p2_similarity_trial20261204.features(movieid,synopsis_sha256,embedding,genreids,directorids,embedding_jina) VALUES(v_mid,v_v->>'synopsis_sha256',(v_v->>'embedding')::public.vector(384),v_genres,v_directors,(v_v->>'embedding_jina')::public.vector(768));
 END LOOP;
 IF (SELECT count(*) FROM public.movies)<>9971 OR (SELECT count(*) FROM p2_similarity_trial20261204.features)<>9971
  OR v_oldmovies IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(m)::text,E'\n' ORDER BY movieid)) FROM public.movies m WHERE movieid NOT IN(SELECT movieid FROM danse_added_movies))
  OR v_oldfeatures IS DISTINCT FROM (SELECT md5(string_agg(to_jsonb(f)::text,E'\n' ORDER BY movieid)) FROM p2_similarity_trial20261204.features f WHERE movieid NOT IN(SELECT movieid FROM danse_added_movies)) THEN RAISE EXCEPTION 'Coverage or original records changed'; END IF;
 IF EXISTS(SELECT 1 FROM p2_similarity_trial20261204.features f JOIN danse_added_movies a USING(movieid) WHERE public.vector_dims(f.embedding)<>384 OR public.vector_dims(f.embedding_jina)<>768 OR abs(1+(f.embedding OPERATOR(public.<#>) f.embedding))>0.00001 OR abs(1+(f.embedding_jina OPERATOR(public.<#>) f.embedding_jina))>0.00001) THEN RAISE EXCEPTION 'Invalid vectors'; END IF;

 SELECT coalesce(max(memberid),0)+1 INTO v_uid FROM public.forum_members;
 INSERT INTO public.forum_members(memberid,name,registered) VALUES(v_uid,'danse',DATE '2026-12-10');
 CREATE TEMP TABLE danse_ratings ON COMMIT DROP AS
 SELECT j.sample_no,j.chinese_title,j.year,j.tmdb_id,j.liked,e.movieid
 FROM jsonb_to_recordset(v_pref->'movies') j(sample_no int,chinese_title text,year int,tmdb_id text,liked boolean)
 JOIN public.movie_external_ids e ON e.source='tmdb' AND e.external_id=j.tmdb_id;
 IF (SELECT count(*) FROM danse_ratings)<>18 OR EXISTS(SELECT 1 FROM danse_ratings r JOIN public.movies m USING(movieid) WHERE m.year_released<>r.year) THEN RAISE EXCEPTION '18 film identities not fully matched'; END IF;
 CREATE TEMP TABLE danse_choices ON COMMIT DROP AS
 SELECT r.movieid,j.aspectid,coalesce(j.peopleid,e.peopleid) AS peopleid,j.liked,j.person_name
 FROM jsonb_to_recordset(v_pref->'choices') j(tmdb_id text,aspectid int,peopleid int,person_tmdb_id text,person_name text,liked boolean)
 JOIN danse_ratings r ON r.tmdb_id=j.tmdb_id
 LEFT JOIN public.people_external_ids e ON e.source='tmdb' AND e.external_id=j.person_tmdb_id;
 IF (SELECT count(*) FROM danse_choices)<>59 OR EXISTS(SELECT 1 FROM danse_choices WHERE person_name IS NOT NULL AND peopleid IS NULL) THEN RAISE EXCEPTION 'Specific person/choice mapping incomplete'; END IF;
 INSERT INTO public.movie_feedback(memberid,movieid,liked) SELECT v_uid,movieid,liked FROM danse_ratings;
 INSERT INTO public.movie_feedback_aspects(memberid,movieid,aspectid,peopleid,liked) SELECT v_uid,movieid,aspectid,peopleid,liked FROM danse_choices;
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_uid)<>18
 OR (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_uid AND liked)<>13
 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_uid)<>59
 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_uid AND liked)<>48
 OR EXISTS((SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=v_uid EXCEPT SELECT movieid,aspectid,peopleid,liked FROM danse_choices)
 UNION ALL (SELECT movieid,aspectid,peopleid,liked FROM danse_choices EXCEPT SELECT movieid,aspectid,peopleid,liked FROM public.movie_feedback_aspects WHERE memberid=v_uid)) THEN RAISE EXCEPTION 'Saved profile differs from user input'; END IF;
 SELECT jsonb_build_object('users',(SELECT jsonb_agg(to_jsonb(u) ORDER BY memberid) FROM public.forum_members u WHERE memberid<>v_uid),'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY memberid,movieid) FROM public.movie_feedback f WHERE memberid<>v_uid),'choices',(SELECT jsonb_agg(to_jsonb(a) ORDER BY reasonid) FROM public.movie_feedback_aspects a WHERE memberid<>v_uid)) INTO v_users_after;
 IF v_users_before IS DISTINCT FROM v_users_after THEN RAISE EXCEPTION 'Other users changed'; END IF;
 CREATE TEMP TABLE danse_import_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO danse_import_export SELECT jsonb_build_object('memberid',v_uid,'user_name','danse','other_users_unchanged',true,'ratings',(SELECT jsonb_agg(to_jsonb(f)) FROM public.movie_feedback f WHERE memberid=v_uid),'choices',(SELECT jsonb_agg(to_jsonb(a)) FROM public.movie_feedback_aspects a WHERE memberid=v_uid),'resolved_input',(SELECT jsonb_agg(to_jsonb(r) ORDER BY sample_no) FROM danse_ratings r),'old_movies_unchanged',true,'old_vectors_unchanged',true,'new_people',(v_plan->>'new_people')::int,'reused_people',(v_plan->>'reused_people')::int,
 'person_map',(SELECT jsonb_agg(to_jsonb(p)) FROM danse_person_map p),
 'movies',(SELECT jsonb_agg(jsonb_build_object('movieid',m.movieid,'tmdb_id',a.tmdb_id,'movie',to_jsonb(m)||jsonb_build_object('tmdb_id',a.tmdb_id::text,'aliases',(SELECT jsonb_agg(title) FROM public.alt_titles WHERE movieid=m.movieid),'genreids',f.genreids,'directors',(SELECT jsonb_agg(jsonb_build_object('peopleid',p.peopleid,'name',p.display_name)) FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=m.movieid AND c.credited_as='D')),'feature',to_jsonb(f)) ORDER BY a.tmdb_id) FROM danse_added_movies a JOIN public.movies m USING(movieid) JOIN p2_similarity_trial20261204.features f USING(movieid)),
 'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),'features',(SELECT count(*) FROM p2_similarity_trial20261204.features)));
 COPY danse_import_export TO 'E:/chatgpt/database/project2/data/task3_danse_20261210/movie_import_verification.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $add_danse_movies$;
