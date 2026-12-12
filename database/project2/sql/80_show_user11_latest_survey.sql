WITH survey AS (
 SELECT * FROM jsonb_to_recordset(pg_read_file('E:/chatgpt/database/project2/data/task3_user11_survey_20261206/confirmed_input.json')::jsonb->'movies')
 AS m(sample_no int,movieid int,chinese_title text)
)
SELECT a.memberid,s.sample_no,s.movieid,s.chinese_title,k.aspect_name,
 CASE WHEN a.liked THEN '喜欢' ELSE '不喜欢' END AS attitude,
 CASE WHEN a.aspectid=4 AND a.peopleid IS NULL THEN '本片演员（未指定姓名）' ELSE p.display_name END AS selected_person
FROM survey s JOIN public.movie_feedback_aspects a ON a.movieid=s.movieid AND a.memberid=11
JOIN public.feedback_aspects k USING(aspectid)
LEFT JOIN public.people p ON p.peopleid=a.peopleid
ORDER BY s.sample_no,a.aspectid;
