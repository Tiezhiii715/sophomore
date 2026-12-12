-- Historical MiniLM candidate: synopsis 73%, genres 18%, directors 9%.
-- Change only the target movieid (969). Read-only; baseline database function is retained.
WITH components AS (
 SELECT * FROM p2_similarity_trial20261204.similar_movies_minilm_80_17_3(969,9950)
), scored AS (
 SELECT movieid,title,year_released,synopsis_similarity,genre_similarity,director_similarity,
   common_genres,common_directors,
   0.73*synopsis_similarity+0.18*genre_similarity+0.09*director_similarity AS similarity
 FROM components
)
SELECT row_number() OVER(ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC) AS rank_no,
 movieid,title,year_released,similarity,synopsis_similarity,genre_similarity,director_similarity,
 common_genres,common_directors
FROM scored
ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC
LIMIT 10;
