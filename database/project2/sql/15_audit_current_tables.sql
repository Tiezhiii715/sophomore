-- Read-only audit: no INSERT/UPDATE/DELETE/ALTER/CREATE TABLE.
-- The only output is a local audit evidence file.
DO $audit_tables$
DECLARE
    t record; col_meta record; fk record; audited_count bigint; cols jsonb; tables jsonb := '[]'::jsonb;
    fks jsonb := '[]'::jsonb; result jsonb; join_sql text; not_null_sql text; blanks bigint;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename LOOP
        EXECUTE format('SELECT count(*) FROM public.%I',t.tablename) INTO audited_count;
        cols := '[]'::jsonb;
        FOR col_meta IN SELECT * FROM information_schema.columns WHERE table_schema='public'
            AND table_name=t.tablename ORDER BY ordinal_position LOOP
            EXECUTE format('SELECT count(*) FROM public.%I WHERE %I IS NULL',t.tablename,col_meta.column_name) INTO blanks;
            cols := cols || jsonb_build_array(jsonb_build_object('name',col_meta.column_name,'type',col_meta.data_type,
                'length',col_meta.character_maximum_length,'nullable',col_meta.is_nullable,'default',col_meta.column_default,
                'identity',col_meta.is_identity,'null_rows',blanks));
        END LOOP;
        tables := tables || jsonb_build_array(jsonb_build_object('name',t.tablename,'rows',audited_count,'columns',cols,
            'constraints',(SELECT coalesce(jsonb_agg(jsonb_build_object('name',conname,'type',contype,
                'validated',convalidated,'definition',pg_get_constraintdef(oid)) ORDER BY conname),'[]'::jsonb)
                FROM pg_constraint WHERE conrelid=format('public.%I',t.tablename)::regclass),
            'indexes',(SELECT coalesce(jsonb_agg(jsonb_build_object('name',indexname,'definition',indexdef) ORDER BY indexname),'[]'::jsonb)
                FROM pg_indexes WHERE schemaname='public' AND tablename=t.tablename)));
    END LOOP;
    -- Check every declared FK against actual data, including nullable references.
    FOR fk IN SELECT * FROM pg_constraint WHERE contype='f'
        AND conrelid IN (SELECT oid FROM pg_class WHERE relnamespace='public'::regnamespace) ORDER BY conrelid,conname LOOP
        SELECT string_agg(format('r.%I=l.%I',b.attname,a.attname),' AND ' ORDER BY k.ord),
            string_agg(format('l.%I IS NOT NULL',a.attname),' AND ' ORDER BY k.ord)
        INTO join_sql,not_null_sql
        FROM unnest(fk.conkey,fk.confkey) WITH ORDINALITY k(lkey,rkey,ord)
        JOIN pg_attribute a ON a.attrelid=fk.conrelid AND a.attnum=k.lkey
        JOIN pg_attribute b ON b.attrelid=fk.confrelid AND b.attnum=k.rkey;
        EXECUTE format('SELECT count(*) FROM %s l WHERE %s AND NOT EXISTS(SELECT 1 FROM %s r WHERE %s)',
            fk.conrelid::regclass,not_null_sql,fk.confrelid::regclass,join_sql) INTO audited_count;
        fks:=fks || jsonb_build_array(jsonb_build_object('table',fk.conrelid::regclass::text,
            'constraint',fk.conname,'target',fk.confrelid::regclass::text,'orphan_rows',audited_count));
    END LOOP;
    result := jsonb_build_object('checked_at',clock_timestamp(),'database',current_database(),'version',version(),
      'tables',tables,'foreign_key_data_checks',fks,
      'movie_countries_exists',to_regclass('public.movie_countries') IS NOT NULL,
      'backup_schemas',(SELECT jsonb_agg(nspname ORDER BY nspname) FROM pg_namespace WHERE nspname LIKE 'p2_%'),
      'unvalidated_constraints',(SELECT count(*) FROM pg_constraint WHERE NOT convalidated AND connamespace='public'::regnamespace),
      'user_triggers',(SELECT coalesce(jsonb_agg(jsonb_build_object('name',tgname,'table',tgrelid::regclass::text,'definition',pg_get_triggerdef(oid))),'[]'::jsonb)
            FROM pg_trigger WHERE NOT tgisinternal AND tgrelid IN (SELECT oid FROM pg_class WHERE relnamespace='public'::regnamespace)),
      'movies',jsonb_build_object(
        'total',(SELECT count(*) FROM public.movies),'old',(SELECT count(*) FROM public.movies WHERE movieid<=9204),
        'new',(SELECT count(*) FROM public.movies WHERE movieid>9204),
        'empty_titles',(SELECT count(*) FROM public.movies WHERE btrim(coalesce(title,''))=''),
        'empty_descriptions',(SELECT count(*) FROM public.movies WHERE btrim(coalesce(description,''))=''),
        'no_tmdb',(SELECT count(*) FROM public.movies m WHERE NOT EXISTS(SELECT 1 FROM public.movie_external_ids e WHERE e.movieid=m.movieid AND source='tmdb')),
        'no_imdb',(SELECT count(*) FROM public.movies m WHERE NOT EXISTS(SELECT 1 FROM public.movie_external_ids e WHERE e.movieid=m.movieid AND source='imdb')),
        'invalid_runtime',(SELECT count(*) FROM public.movies WHERE runtime<=0),
        'missing_runtime_old',(SELECT count(*) FROM public.movies WHERE movieid<=9204 AND runtime IS NULL),
        'new_missing_required',(SELECT count(*) FROM public.movies m WHERE movieid>9204 AND
            (btrim(coalesce(title,''))='' OR country IS NULL OR year_released IS NULL OR runtime IS NULL
             OR btrim(coalesce(description,''))='' OR NOT EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid)
             OR NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND credited_as='D')
             OR NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND credited_as='A'))),
        'recent_cn_new',(SELECT count(*) FROM public.movies WHERE movieid>9204 AND country='cn' AND year_released>=2024),
        'no_genres_old',(SELECT count(*) FROM public.movies m WHERE movieid<=9204 AND NOT EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid)),
        'no_directors_old',(SELECT count(*) FROM public.movies m WHERE movieid<=9204 AND NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND credited_as='D')),
        'no_actors_old',(SELECT count(*) FROM public.movies m WHERE movieid<=9204 AND NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND credited_as='A')),
        'deleted_ids_remaining',(SELECT count(*) FROM public.movies JOIN p2_before_exclude753_20261203.exclusion_manifest USING(movieid)),
        'new_rows_unchanged_since_adjustment',NOT EXISTS(SELECT * FROM public.movies WHERE movieid>9204 EXCEPT SELECT * FROM p2_before_exclude753_20261203.movies WHERE movieid>9204)
            AND NOT EXISTS(SELECT * FROM p2_before_exclude753_20261203.movies WHERE movieid>9204 EXCEPT SELECT * FROM public.movies WHERE movieid>9204)),
      'genres',(SELECT jsonb_agg(to_jsonb(g) ORDER BY genreid) FROM public.genres g),
      'genre_sequence',jsonb_build_object('last_value',(SELECT last_value FROM public.genres_genreid_seq),'is_called',(SELECT is_called FROM public.genres_genreid_seq)),
      'credits_roles',(SELECT jsonb_object_agg(credited_as,n) FROM (SELECT credited_as,count(*) AS n FROM public.credits GROUP BY credited_as) x),
      'movie_external_id_sources',(SELECT jsonb_object_agg(source,n) FROM (SELECT source,count(*) AS n FROM public.movie_external_ids GROUP BY source) x),
      'feedback',jsonb_build_object('rows',(SELECT count(*) FROM public.movie_feedback),
        'likes',(SELECT count(*) FROM public.movie_feedback WHERE liked),'dislikes',(SELECT count(*) FROM public.movie_feedback WHERE NOT liked),
        'duplicate_pairs',(SELECT count(*) FROM (SELECT memberid,movieid FROM public.movie_feedback GROUP BY memberid,movieid HAVING count(*)>1) q)),
      'people',jsonb_build_object('empty_display_names',(SELECT count(*) FROM public.people WHERE btrim(coalesce(display_name,''))=''),
        'without_credits',(SELECT count(*) FROM public.people p WHERE NOT EXISTS(SELECT 1 FROM public.credits c WHERE c.peopleid=p.peopleid)),
        'same_display_name_groups',(SELECT count(*) FROM (SELECT lower(btrim(display_name)) FROM public.people GROUP BY 1 HAVING count(*)>1) x)),
      'alt_titles',jsonb_build_object('unassigned_rows',(SELECT count(*) FROM public.alt_titles WHERE movieid IS NULL),
        'empty_titles',(SELECT count(*) FROM public.alt_titles WHERE btrim(title)='')),
      'forum_ancestry',(SELECT jsonb_agg(to_jsonb(q)) FROM (SELECT postid,topicid,ancestry FROM public.forum_posts WHERE ancestry IS NOT NULL ORDER BY postid) q),
      'merge_people_rows',(SELECT jsonb_agg(to_jsonb(q)) FROM public.merge_people q),
      'normalized_title_year_country_groups',(SELECT coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb) FROM (
        SELECT lower(regexp_replace(title,'[^[:alnum:]]','','g')) AS normalized_title,year_released,country,
          jsonb_agg(jsonb_build_object('movieid',movieid,'title',title,'runtime',runtime) ORDER BY movieid) AS movies
        FROM public.movies GROUP BY 1,year_released,country HAVING count(*)>1 ORDER BY 1 LIMIT 30) q)
    );
    EXECUTE format('COPY (SELECT %L::jsonb AS audit) TO %L WITH (FORMAT csv,HEADER true,ENCODING ''UTF8'')',
      result::text,'E:/chatgpt/database/project2/data/current_tables_audit_20261204.csv');
END
$audit_tables$;
