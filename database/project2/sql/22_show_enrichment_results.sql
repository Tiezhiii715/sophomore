SELECT item,result FROM (VALUES
('total_movies',(SELECT count(*)::text FROM public.movies)),
('old_with_genres',(SELECT count(*)::text FROM public.movies m WHERE movieid<=9204 AND EXISTS(SELECT 1 FROM public.movie_genres g WHERE g.movieid=m.movieid))),
('old_with_directors',(SELECT count(*)::text FROM public.movies m WHERE movieid<=9204 AND EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND credited_as='D'))),
('old_with_cast',(SELECT count(*)::text FROM public.movies m WHERE movieid<=9204 AND EXISTS(SELECT 1 FROM public.credits c WHERE c.movieid=m.movieid AND credited_as='A'))),
('new_movies',(SELECT count(*)::text FROM public.movies WHERE movieid>9204)),
('genre_links',(SELECT count(*)::text FROM public.movie_genres)),
('credits',(SELECT count(*)::text FROM public.credits))
) q(item,result);
