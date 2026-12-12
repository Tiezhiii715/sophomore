-- Historical MiniLM results under frozen 73/18/9 weights; default is now Jina.
WITH targets(query_no,target_movieid) AS (
 VALUES(1,9271),(2,9399),(3,9611),(4,10667),(5,252)
), components AS (
 SELECT t.*,r.* FROM targets t
 CROSS JOIN LATERAL p2_similarity_trial20261204.similar_movies_minilm_80_17_3(t.target_movieid,9950) r
), scored AS (
 SELECT *,0.73*synopsis_similarity+0.18*genre_similarity+0.09*director_similarity AS test_similarity
 FROM components
), ranked AS (
 SELECT *,row_number() OVER(PARTITION BY target_movieid
   ORDER BY test_similarity DESC,synopsis_similarity DESC,movieid ASC) AS test_rank
 FROM scored
)
SELECT target_movieid AS "目标编号",test_rank AS "排名",movieid AS "电影编号",title AS "电影",
 round(test_similarity::numeric,4) AS "总分",
 round(synopsis_similarity::numeric,4) AS "简介",
 round(genre_similarity::numeric,4) AS "题材",
 round(director_similarity::numeric,4) AS "导演"
FROM ranked WHERE test_rank<=10 ORDER BY query_no,test_rank;
