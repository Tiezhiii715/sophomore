SELECT 'total_movies' AS item,count(*)::text AS result FROM public.movies
UNION ALL SELECT 'original_movies_with_description',count(*)::text FROM public.movies WHERE movieid<=9204 AND btrim(coalesce(description,''))<>''
UNION ALL SELECT 'new_movies_with_description',count(*)::text FROM public.movies WHERE movieid>9204 AND btrim(coalesce(description,''))<>''
UNION ALL SELECT 'original_movies_still_null',count(*)::text FROM public.movies WHERE movieid<=9204 AND btrim(coalesce(description,''))=''
UNION ALL SELECT 'tmdb_mappings',count(*)::text FROM public.movie_external_ids WHERE source='tmdb'
UNION ALL SELECT 'imdb_mappings',count(*)::text FROM public.movie_external_ids WHERE source='imdb'
UNION ALL SELECT 'movie_genre_links',count(*)::text FROM public.movie_genres
UNION ALL SELECT 'movie_countries_removed',(to_regclass('public.movie_countries') IS NULL)::text
UNION ALL SELECT 'next_genre_id',(last_value+1)::text FROM public.genres_genreid_seq;
