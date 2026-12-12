CREATE OR REPLACE FUNCTION p2_similarity_trial20261204.similar_movies(p_target integer, p_limit integer DEFAULT 10)
 RETURNS TABLE(rank_no integer, movieid integer, title text, year_released integer, synopsis_similarity double precision, genre_similarity double precision, director_similarity double precision, similarity double precision, common_genres text[], common_directors text[], synopsis_rank integer)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'p2_similarity_trial20261204'
AS $function$
 WITH target AS (
   SELECT * FROM p2_similarity_trial20261204.features WHERE movieid=p_target
 ), components AS (
   SELECT f.movieid,m.title::text,m.year_released,
     greatest(-1.0,least(1.0,1.0-(f.embedding_jina OPERATOR(public.<=>) t.embedding_jina))) AS synopsis_similarity,
     (SELECT count(*) FROM unnest(f.genreids) AS g(id) WHERE g.id=ANY(t.genreids))::double precision
       /sqrt(cardinality(f.genreids)::double precision*cardinality(t.genreids)) AS genre_similarity,
     (SELECT count(*) FROM unnest(f.directorids) AS d(id) WHERE d.id=ANY(t.directorids))::double precision
       /sqrt(cardinality(f.directorids)::double precision*cardinality(t.directorids)) AS director_similarity,
     ARRAY(SELECT genre_name FROM public.genres g WHERE g.genreid=ANY(f.genreids) AND g.genreid=ANY(t.genreids) ORDER BY genreid) AS common_genres,
     ARRAY(SELECT display_name FROM public.people p WHERE p.peopleid=ANY(f.directorids) AND p.peopleid=ANY(t.directorids) ORDER BY peopleid) AS common_directors
   FROM p2_similarity_trial20261204.features f CROSS JOIN target t JOIN public.movies m ON m.movieid=f.movieid
   WHERE f.movieid<>p_target
 ), scored AS (
   SELECT *,0.91*synopsis_similarity+0.04*genre_similarity+0.05*director_similarity AS similarity,
     row_number() OVER(ORDER BY synopsis_similarity DESC,movieid ASC)::integer AS synopsis_rank
   FROM components
 )
 SELECT row_number() OVER(ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC)::integer AS rank_no,
   movieid,title,year_released,synopsis_similarity,genre_similarity,director_similarity,
   similarity,common_genres,common_directors,synopsis_rank
 FROM scored ORDER BY similarity DESC,synopsis_similarity DESC,movieid ASC LIMIT greatest(p_limit,0)
 $function$
