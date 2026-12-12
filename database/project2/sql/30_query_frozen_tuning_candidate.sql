-- Read-only preview of frozen training weights; the original function remains unchanged.
-- Set the movieid below to the target movie; 9950 requests all other movies before re-ranking.
WITH components AS (
 SELECT * FROM p2_similarity_trial20261204.similar_movies(969,9950)
), scored AS (
 SELECT movieid,title,year_released,synopsis_similarity,genre_similarity,director_similarity,
   common_genres,common_directors,
   0.66*synopsis_similarity+0.26*genre_similarity+0.08*director_similarity AS similarity
 FROM components
)
SELECT row_number() OVER(ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC) AS rank_no,
 movieid,title,year_released,similarity,synopsis_similarity,genre_similarity,director_similarity,
 common_genres,common_directors
FROM scored
ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC
LIMIT 10;
