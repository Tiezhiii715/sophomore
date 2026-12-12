COPY (
 SELECT verification || jsonb_build_object('checked_at',clock_timestamp(),
  'people_now',(SELECT count(*) FROM public.people),'movies_now',(SELECT count(*) FROM public.movies),
  'deleted_person_ids_remaining',(SELECT count(*) FROM public.people JOIN p2_before_people_dedup20261204.person_remap ON peopleid=drop_peopleid),
  'old_person_ids_still_referenced',(SELECT count(*) FROM public.credits JOIN p2_before_people_dedup20261204.person_remap ON peopleid=drop_peopleid),
  'charlie_kaufman_rows',(SELECT jsonb_agg(to_jsonb(p)) FROM public.people p WHERE peopleid IN (7363,16492)),
  'charlie_kaufman_external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e WHERE peopleid=7363),
  'same_display_name_groups',(SELECT count(*) FROM (SELECT lower(btrim(display_name)) FROM public.people GROUP BY 1 HAVING count(*)>1) q)
 ) AS verification FROM p2_before_people_dedup20261204.dedup_verification
) TO 'E:/chatgpt/database/project2/data/people_dedup_verification_20261204.csv' WITH (FORMAT csv,HEADER true,ENCODING 'UTF8');
