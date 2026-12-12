COPY (
 SELECT verification || jsonb_build_object('committed_state_checked_at',clock_timestamp(),
   'committed_total_movies',(SELECT count(*) FROM public.movies),
   'committed_target_movies_remaining',(SELECT count(*) FROM public.movies m JOIN p2_before_exclude753_20261203.exclusion_manifest e USING(movieid)),
   'committed_new_movies',(SELECT count(*) FROM public.movies WHERE movieid>9204),
   'committed_missing_descriptions',(SELECT count(*) FROM public.movies WHERE btrim(coalesce(description,''))='')) AS verification
 FROM p2_before_exclude753_20261203.exclusion_verification
) TO 'E:/chatgpt/database/project2/data/exclusion_753_verification.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
