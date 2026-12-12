-- Read-only display of the persisted user11 preferences, with readable names.
SELECT a.reasonid,a.memberid,a.movieid,m.title AS movie_title,
       a.aspectid,k.aspect_name,a.peopleid,p.display_name AS person_name,
       a.liked,CASE WHEN a.liked THEN '喜欢' ELSE '不喜欢' END AS attitude
FROM public.movie_feedback_aspects a
JOIN public.movies m ON m.movieid=a.movieid
JOIN public.feedback_aspects k ON k.aspectid=a.aspectid
LEFT JOIN public.people p ON p.peopleid=a.peopleid
WHERE a.memberid=11
ORDER BY a.movieid,a.aspectid,a.peopleid;
