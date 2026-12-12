DO $yjx_person_lookup$
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 CREATE TEMP TABLE yjx_person_lookup(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_person_lookup SELECT jsonb_build_object(
 'people',(SELECT jsonb_agg(to_jsonb(p)) FROM public.people p),
 'aliases',(SELECT jsonb_agg(to_jsonb(a)) FROM public.people_aliases a),
 'external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e),
 'named_credits',(SELECT jsonb_agg(to_jsonb(c)) FROM public.credits c WHERE peopleid IN(4891,8473)));
 COPY yjx_person_lookup TO 'E:/chatgpt/database/project2/data/task3_yjx_20261206/person_lookup.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $yjx_person_lookup$;
