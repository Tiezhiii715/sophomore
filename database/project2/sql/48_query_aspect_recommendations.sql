-- Active recommendation query. Independent signed contributions are summed.
-- Adopted 2026-12-10: independent genre votes x0.1 (both signs); content and
-- Overall rank votes x1; actor/director +/-0.7. Overall similarity stays 91/4/5.
SELECT * FROM p2_similarity_trial20261204.recommend_movies(11,10,100);

-- Inspect why a candidate receives its score (replace 9453 as needed).
SELECT d.feedback_movieid,m.title AS reference_movie,a.aspect_name,
       d.peopleid,d.liked,d.neighbor_rank,d.magnitude,d.contribution
FROM p2_similarity_trial20261204.recommendation_contributions(11,100) d
JOIN public.movies m ON m.movieid=d.feedback_movieid
JOIN public.feedback_aspects a ON a.aspectid=d.aspectid
WHERE d.movieid=9453
ORDER BY d.feedback_movieid,d.reasonid;
