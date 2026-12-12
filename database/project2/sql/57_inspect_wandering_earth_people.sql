-- Read-only deduplication review for the approved single-film addition.
DO $inspect_wandering_earth_people$
DECLARE v_source jsonb;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    v_source:=pg_read_file('E:/chatgpt/database/project2/data/task3_mcr_20261206/wandering_earth_source.json')::jsonb;
    CREATE TEMP TABLE source_people ON COMMIT DROP AS
        SELECT (p->>'id')::integer AS external_id,p->>'name' AS name,(p->>'aliases')::jsonb AS aliases
        FROM jsonb_array_elements(v_source->'people') p;
    CREATE TEMP TABLE person_review ON COMMIT DROP AS
    SELECT s.*,
        (SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e WHERE e.source='tmdb' AND e.external_id=s.external_id::text) AS id_matches,
        (SELECT jsonb_agg(jsonb_build_object('peopleid',p.peopleid,'display_name',p.display_name,'born',p.born,
            'external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e WHERE e.peopleid=p.peopleid)) ORDER BY p.peopleid)
         FROM public.people p WHERE EXISTS (
            SELECT 1 FROM (SELECT s.name AS alias UNION SELECT jsonb_array_elements_text(s.aliases)) n
            WHERE lower(btrim(n.alias))=lower(btrim(p.display_name))
               OR EXISTS(SELECT 1 FROM public.people_aliases a WHERE a.peopleid=p.peopleid AND lower(btrim(a.alias))=lower(btrim(n.alias)))
        )) AS name_matches
    FROM source_people s;
    CREATE TEMP TABLE catalog_addition_preflight(payload jsonb) ON COMMIT DROP;
    INSERT INTO catalog_addition_preflight SELECT jsonb_build_object('people',(SELECT jsonb_agg(to_jsonb(p) ORDER BY external_id) FROM person_review p),
        'genres',(SELECT jsonb_agg(to_jsonb(g) ORDER BY genreid) FROM public.genres g),
        'columns',(SELECT jsonb_agg(jsonb_build_object('table',table_name,'column',column_name,'default',column_default,'nullable',is_nullable) ORDER BY table_name,ordinal_position)
            FROM information_schema.columns WHERE table_schema='public' AND table_name IN('movies','people','alt_titles','import_runs')),
        'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),
            'credits',(SELECT count(*) FROM public.credits),'features',(SELECT count(*) FROM p2_similarity_trial20261204.features)),
        'movie_ids',(SELECT jsonb_agg(jsonb_build_object('movieid',movieid,'title',title,'year',year_released)) FROM public.movies WHERE year_released=2019 AND country='cn'));
    COPY catalog_addition_preflight TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/catalog_addition_preflight.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$inspect_wandering_earth_people$;
