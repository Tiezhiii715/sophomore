SELECT u.name AS user_name,a.memberid,a.movieid,m.title AS movie_title,
       k.aspect_name,a.peopleid,
       CASE WHEN a.peopleid IS NOT NULL THEN p.display_name
            WHEN a.aspectid=4 THEN '本片已记录演员（未指定个人）' END AS selected_people,
       a.liked,CASE WHEN a.liked THEN '喜欢' ELSE '不喜欢' END AS attitude
FROM public.movie_feedback_aspects a JOIN public.forum_members u USING(memberid)
JOIN public.movies m ON m.movieid=a.movieid
JOIN public.feedback_aspects k ON k.aspectid=a.aspectid
LEFT JOIN public.people p ON p.peopleid=a.peopleid
WHERE u.name='mcr'
ORDER BY a.movieid,a.aspectid;
