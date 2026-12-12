SELECT item,result FROM (VALUES
('total_movies',(SELECT count(*)::text FROM public.movies)),
('retained_old_movies',(SELECT count(*)::text FROM public.movies WHERE movieid<=9204)),
('new_movies',(SELECT count(*)::text FROM public.movies WHERE movieid>9204)),
('deleted_original_movies',(SELECT count(*)::text FROM p2_before_exclude753_20261203.exclusion_manifest)),
('deleted_ids_remaining',(SELECT count(*)::text FROM public.movies JOIN p2_before_exclude753_20261203.exclusion_manifest USING(movieid))),
('missing_descriptions',(SELECT count(*)::text FROM public.movies WHERE btrim(coalesce(description,''))='')),
('retained_rows_unchanged',(SELECT verification->>'all_retained_rows_and_unrelated_tables_unchanged' FROM p2_before_exclude753_20261203.exclusion_verification))
) AS q(item,result);
