DO $lookup_shen_teng$
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    CREATE TEMP TABLE selected_person_lookup(payload jsonb) ON COMMIT DROP;
    INSERT INTO selected_person_lookup WITH matched AS (
        SELECT DISTINCT p.peopleid FROM public.people p
        WHERE p.display_name IN('沈腾','沈騰','Shen Teng','Teng Shen')
           OR (p.display_name ILIKE '%shen%' AND p.display_name ILIKE '%teng%')
           OR EXISTS(SELECT 1 FROM public.people_aliases a WHERE a.peopleid=p.peopleid AND trim(a.alias) IN('沈腾','沈騰','Shen Teng','Teng Shen'))
    ) SELECT jsonb_build_object(
        'people',(SELECT jsonb_agg(to_jsonb(p)||jsonb_build_object('aliases',
            (SELECT jsonb_agg(alias ORDER BY alias) FROM public.people_aliases a WHERE a.peopleid=p.peopleid)))
            FROM public.people p JOIN matched m USING(peopleid)),
        'external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e JOIN matched m USING(peopleid)),
        'credits',(SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('movie_title',f.title)) FROM public.credits c JOIN matched m USING(peopleid)
            JOIN public.movies f USING(movieid)));
    COPY selected_person_lookup TO 'E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/shen_teng_lookup.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$lookup_shen_teng$;
