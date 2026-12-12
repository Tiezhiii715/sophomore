DO $inspect_user11_survey$
BEGIN
 IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
 CREATE TEMP TABLE yjx_additional_lookup(payload jsonb) ON COMMIT DROP;
 INSERT INTO yjx_additional_lookup SELECT jsonb_build_object(
 'user',(SELECT to_jsonb(u) FROM public.forum_members u WHERE memberid=11 AND name='p2_user_trial_01'),
 'movies',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object('tmdb_id',e.external_id)) FROM public.movies m JOIN public.movie_external_ids e USING(movieid) WHERE e.source='tmdb' AND e.external_id IN('278','10997','157336','129','597','11216','20453','804','637','37165','27205','5528','10451','338','360814','313369','535167','194','286217','109600','1173076','838240')),
 'ratings',(SELECT jsonb_agg(to_jsonb(f)) FROM public.movie_feedback f WHERE memberid=11),
 'choices',(SELECT jsonb_agg(to_jsonb(a)) FROM public.movie_feedback_aspects a WHERE memberid=11),
 'people',(SELECT jsonb_agg(to_jsonb(p)) FROM public.people p),
 'aliases',(SELECT jsonb_agg(to_jsonb(a)) FROM public.people_aliases a),
 'external_ids',(SELECT jsonb_agg(to_jsonb(e)) FROM public.people_external_ids e),
 'counts',jsonb_build_object('movies',(SELECT count(*) FROM public.movies),'people',(SELECT count(*) FROM public.people),'features',(SELECT count(*) FROM p2_similarity_trial20261204.features)));
 COPY yjx_additional_lookup TO 'E:/chatgpt/database/project2/data/task3_user11_survey_20261206/preflight.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $inspect_user11_survey$;
