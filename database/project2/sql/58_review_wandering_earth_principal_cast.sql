DO $review_wandering_earth_cast$
DECLARE v_plan jsonb;
BEGIN
    v_plan:=pg_read_file('E:/chatgpt/database/project2/data/task3_mcr_20261206/wandering_earth_import_plan.json')::jsonb;
    CREATE TEMP TABLE principal_cast_review(payload jsonb) ON COMMIT DROP;
    INSERT INTO principal_cast_review SELECT jsonb_agg(jsonb_build_object('tmdb_id',(s->>'id')::integer,'name',s->>'name',
        'matches',(SELECT jsonb_agg(to_jsonb(p)||jsonb_build_object('external_ids',
            (SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e WHERE e.peopleid=p.peopleid)))
            FROM public.people p WHERE EXISTS(
                SELECT 1 FROM jsonb_array_elements_text(s->'search_variants') n(alias)
                WHERE regexp_replace(lower(n.alias),'[^[:alnum:]]','','g')
                    IN(regexp_replace(lower(p.display_name),'[^[:alnum:]]','','g'),
                       regexp_replace(lower(concat_ws(' ',p.surname,p.first_name)),'[^[:alnum:]]','','g'))
                OR EXISTS(SELECT 1 FROM public.people_aliases a WHERE a.peopleid=p.peopleid
                    AND regexp_replace(lower(a.alias),'[^[:alnum:]]','','g')=regexp_replace(lower(n.alias),'[^[:alnum:]]','','g'))
            )))) FROM jsonb_array_elements(v_plan->'people') s;
    COPY principal_cast_review TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/principal_cast_review.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$review_wandering_earth_cast$;
