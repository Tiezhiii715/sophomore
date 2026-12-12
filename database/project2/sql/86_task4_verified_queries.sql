-- Project2 Task 4: saved real queries, 2026-12-11.
-- Parameters rendered from the saved run with psycopg.sql.Literal.
-- This export did not execute SQL or call the API.
BEGIN READ ONLY;
SET LOCAL statement_timeout = '10s';

-- Q1: 中国最早的一部电影
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('cn')
ORDER BY m.year_released ASC NULLS LAST, m.movieid ASC
LIMIT 1;

-- Q2: 葛优在冯小刚导演的哪些电影里出演过？
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE EXISTS (SELECT 1 FROM public.credits cr0 WHERE cr0.movieid = m.movieid AND cr0.credited_as = 'A' AND cr0.peopleid IN (5037, 16133))
  AND EXISTS (SELECT 1 FROM public.credits cr1 WHERE cr1.movieid = m.movieid AND cr1.credited_as = 'D' AND cr1.peopleid IN (4437))
ORDER BY m.year_released ASC NULLS LAST, m.movieid ASC
LIMIT 100;

-- Q3: 按国家统计电影数量，列出数量最多的10个国家
SELECT c.country_name AS label, COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
GROUP BY c.country_code, c.country_name
ORDER BY movie_count DESC NULLS LAST, c.country_code, c.country_name ASC NULLS LAST
LIMIT 10;

-- Q4: 列出2015年至2023年中国出品的电影，按年份从新到旧取10部
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('cn')
  AND m.year_released BETWEEN 2015 AND 2023
ORDER BY m.year_released DESC NULLS LAST, m.movieid ASC
LIMIT 10;

-- Q5: 库里最新的5部日本电影是什么？
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('jp')
ORDER BY m.year_released DESC NULLS LAST, m.movieid ASC
LIMIT 5;

-- Q6: 列出2000年以后时长至少120分钟的美国电影，按时长从长到短取10部
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.country IN ('us')
  AND m.year_released > 2000
  AND m.runtime >= 120
ORDER BY m.runtime DESC NULLS LAST, m.movieid ASC
LIMIT 10;

-- Q7: 列出同时属于动画和家庭题材的电影，按年份从新到旧取10部
SELECT m.movieid, m.title, m.year_released, c.country_name, m.runtime
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE EXISTS (SELECT 1 FROM public.movie_genres mg0 WHERE mg0.movieid = m.movieid AND mg0.genreid IN (3))
  AND EXISTS (SELECT 1 FROM public.movie_genres mg1 WHERE mg1.movieid = m.movieid AND mg1.genreid IN (8))
ORDER BY m.year_released DESC NULLS LAST, m.movieid ASC
LIMIT 10;

-- Q8: 库里有多少部纪录片？
SELECT COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE EXISTS (SELECT 1 FROM public.movie_genres mg0 WHERE mg0.movieid = m.movieid AND mg0.genreid IN (6));

-- Q9: 按年份统计2010年至2020年的电影数量，按年份从早到晚排列
SELECT m.year_released AS label, COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country
WHERE m.year_released BETWEEN 2010 AND 2020
GROUP BY m.year_released
ORDER BY label ASC NULLS LAST, m.year_released ASC NULLS LAST
LIMIT 20;

-- Q10: 统计2000年以后的各题材电影数量，按数量从多到少排列
SELECT g.genre_name AS label, COUNT(DISTINCT m.movieid) AS movie_count
FROM public.movies m LEFT JOIN public.countries c ON c.country_code = m.country JOIN public.movie_genres mg ON mg.movieid = m.movieid JOIN public.genres g ON g.genreid = mg.genreid
WHERE m.year_released > 2000
GROUP BY g.genreid, g.genre_name
ORDER BY movie_count DESC NULLS LAST, g.genreid, g.genre_name ASC NULLS LAST
LIMIT 100;

ROLLBACK;
