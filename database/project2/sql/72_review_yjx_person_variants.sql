DO $review_yjx_person_variants$
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 CREATE TEMP TABLE yjx_person_variant_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_person_variant_export SELECT jsonb_build_object('credits',
 (SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('title',m.title,'tmdb_id',e.external_id))
 FROM public.credits c JOIN public.movies m USING(movieid)
 LEFT JOIN public.movie_external_ids e ON e.movieid=m.movieid AND e.source='tmdb'
 WHERE c.peopleid IN(2691,9033,4068,20828,15475,9050,15142)));
 COPY yjx_person_variant_export TO 'E:/chatgpt/database/project2/data/task3_yjx_additional_20261206/person_variant_review.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $review_yjx_person_variants$;
