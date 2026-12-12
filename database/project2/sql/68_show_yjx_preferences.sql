SELECT u.name AS user_name,u.memberid,m.movieid,m.title AS movie_title,m.year_released,
 k.aspect_name,a.liked,CASE WHEN a.liked THEN '喜欢' ELSE '不喜欢' END AS attitude,
 CASE WHEN a.peopleid IS NOT NULL THEN p.display_name
      WHEN a.aspectid IN(3,4) THEN '本片对应人员（未指定具体姓名）' ELSE NULL END AS selected_person
FROM public.forum_members u
JOIN public.movie_feedback_aspects a USING(memberid)
JOIN public.movies m USING(movieid)
JOIN public.feedback_aspects k USING(aspectid)
LEFT JOIN public.people p ON p.peopleid=a.peopleid
WHERE u.name='yjx'
ORDER BY a.movieid,a.aspectid,a.peopleid;
