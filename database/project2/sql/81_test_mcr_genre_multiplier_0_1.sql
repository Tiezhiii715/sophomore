-- Local experiment only: no feedback or persistent scoring function changes.
DO $test_mcr_genre_point_one$
DECLARE v_uid int:=12;
BEGIN
 IF current_database()<>'project2' OR NOT EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=v_uid AND name='mcr') THEN RAISE EXCEPTION 'Wrong database/user'; END IF;
 IF (SELECT count(*) FROM public.movie_feedback WHERE memberid=v_uid)<>8 OR (SELECT count(*) FROM public.movie_feedback_aspects WHERE memberid=v_uid)<>12 OR EXISTS(SELECT 1 FROM public.movie_feedback_aspects WHERE memberid=v_uid AND NOT liked) THEN RAISE EXCEPTION 'Unexpected mcr preferences'; END IF;
 IF to_regprocedure('p2_similarity_trial20261204.genre_cosine_without_drama(integer[],integer[])') IS NULL THEN RAISE EXCEPTION 'Drama exclusion missing'; END IF;
 CREATE TEMP TABLE mcr_point_one_details ON COMMIT DROP AS
 SELECT d.*,CASE WHEN aspectid=2 THEN 0.1::numeric ELSE 1::numeric END AS aspect_weight,
 d.contribution*CASE WHEN aspectid=2 THEN 0.1::numeric ELSE 1::numeric END AS scaled_contribution
 FROM p2_similarity_trial20261204.recommendation_contributions(v_uid,100) d;
 CREATE TEMP TABLE mcr_point_one_top10 ON COMMIT DROP AS
 WITH totals AS (
  SELECT movieid,sum(scaled_contribution) AS score,
   coalesce(sum(scaled_contribution) FILTER(WHERE liked),0) AS positive_support,
   -coalesce(sum(scaled_contribution) FILTER(WHERE NOT liked),0) AS negative_penalty,
   count(*) FILTER(WHERE liked)::int AS positive_reasons,count(*) FILTER(WHERE NOT liked)::int AS negative_reasons
  FROM mcr_point_one_details GROUP BY movieid HAVING count(*) FILTER(WHERE liked)>0
 ),ranked AS (SELECT row_number() OVER(ORDER BY score DESC,positive_support DESC,movieid)::int AS rank_no,* FROM totals)
 SELECT r.*,m.title,m.year_released FROM ranked r JOIN public.movies m USING(movieid) ORDER BY rank_no LIMIT 10;
 IF (SELECT count(DISTINCT movieid) FROM mcr_point_one_top10)<>10 OR EXISTS(SELECT 1 FROM mcr_point_one_top10 r JOIN public.movie_feedback f USING(movieid) WHERE f.memberid=v_uid) THEN RAISE EXCEPTION 'Invalid recommendation list'; END IF;
 CREATE TEMP TABLE mcr_point_one_preferences(payload jsonb) ON COMMIT DROP;
 INSERT INTO mcr_point_one_preferences SELECT jsonb_build_object('memberid',v_uid,'user_name','mcr','read_only_run',true,
 'ratings',(SELECT jsonb_agg(to_jsonb(f)) FROM public.movie_feedback f WHERE memberid=v_uid),
 'choices',(SELECT jsonb_agg(to_jsonb(a)) FROM public.movie_feedback_aspects a WHERE memberid=v_uid),
 'person_credits',(SELECT jsonb_agg(to_jsonb(c)) FROM public.credits c WHERE c.peopleid IN(SELECT c2.peopleid FROM public.credits c2 JOIN public.movie_feedback_aspects a ON a.movieid=c2.movieid AND a.memberid=v_uid WHERE (a.aspectid=3 AND c2.credited_as='D') OR (a.aspectid=4 AND c2.credited_as='A'))));
 COPY mcr_point_one_preferences TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/genre_0_1_trial/saved_preferences.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
 CREATE TEMP TABLE mcr_point_one_export(payload jsonb) ON COMMIT DROP;
 INSERT INTO mcr_point_one_export SELECT jsonb_build_object('memberid',v_uid,'user_name','mcr','movies',8,'choices',12,'negative_choices',0,
 'genre_independent_multiplier',0.1,'overall_weights',jsonb_build_object('synopsis',0.91,'genres',0.04,'directors',0.05),'excluded_genre','Drama',
 'candidate_count',(SELECT count(DISTINCT movieid) FROM mcr_point_one_details WHERE liked),
 'recommendations',(SELECT jsonb_agg(to_jsonb(r)||jsonb_build_object('description',m.description,
 'tmdb_id',(SELECT external_id FROM public.movie_external_ids e WHERE source='tmdb' AND movieid=r.movieid),
 'aliases',(SELECT jsonb_agg(title) FROM public.alt_titles WHERE movieid=r.movieid),
 'sources',(SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('reference_title',sm.title,'aspect_name',a.aspect_name) ORDER BY scaled_contribution DESC,d.reasonid)
 FROM mcr_point_one_details d JOIN public.movies sm ON sm.movieid=d.feedback_movieid JOIN public.feedback_aspects a USING(aspectid) WHERE d.movieid=r.movieid)) ORDER BY rank_no)
 FROM mcr_point_one_top10 r JOIN public.movies m USING(movieid)),
 'all_contributions',(SELECT jsonb_agg(to_jsonb(d)||jsonb_build_object('original_contribution',d.contribution,'contribution',d.scaled_contribution) ORDER BY reasonid,movieid) FROM mcr_point_one_details d));
 COPY mcr_point_one_export TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/genre_0_1_trial/recommendation_sql.csv' WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END $test_mcr_genre_point_one$;
