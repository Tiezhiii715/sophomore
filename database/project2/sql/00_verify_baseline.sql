-- Read-only verification of the original FilmDB import.
WITH checks(table_name, expected_rows, actual_rows) AS (
    VALUES
        ('merge_people', 5, (SELECT count(*) FROM public.merge_people)),
        ('countries', 185, (SELECT count(*) FROM public.countries)),
        ('movies', 9204, (SELECT count(*) FROM public.movies)),
        ('people', 16489, (SELECT count(*) FROM public.people)),
        ('credits', 46850, (SELECT count(*) FROM public.credits)),
        ('forum_members', 10, (SELECT count(*) FROM public.forum_members)),
        ('forum_topics', 3, (SELECT count(*) FROM public.forum_topics)),
        ('forum_posts', 9, (SELECT count(*) FROM public.forum_posts)),
        ('films_francais', 11, (SELECT count(*) FROM public.films_francais)),
        ('alt_titles', 3365, (SELECT count(*) FROM public.alt_titles)),
        ('movie_title_ft_index2', 0, (SELECT count(*) FROM public.movie_title_ft_index2))
)
SELECT current_database() AS database,
       (SELECT count(*) FROM information_schema.tables
        WHERE table_schema = 'public' AND table_type = 'BASE TABLE') AS base_tables,
       (SELECT actual_rows FROM checks WHERE table_name = 'movies') AS movies,
       bool_and(actual_rows = expected_rows)
           AND current_database() = 'project2'
           AND (SELECT count(*) FROM information_schema.tables
                WHERE table_schema = 'public' AND table_type = 'BASE TABLE') = 11
           AS baseline_matches
FROM checks;

