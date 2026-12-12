-- 哪吒之魔童闹海：简介80%、题材17%、导演3%。
SELECT rank_no AS "排名",title AS "电影",round(similarity::numeric,4) AS "总分",
 round(synopsis_similarity::numeric,4) AS "简介",
 round(genre_similarity::numeric,4) AS "题材",
 round(director_similarity::numeric,4) AS "导演"
FROM p2_similarity_trial20261204.similar_movies(10414,10);
