-- Read-only preflight: current rating snapshot and actors/directors of movie 7369.
DO $inspect_user_aspect_input$
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    CREATE TEMP TABLE user_aspect_preflight(payload jsonb) ON COMMIT DROP;
    INSERT INTO user_aspect_preflight SELECT jsonb_build_object('read_at',clock_timestamp(),
        'member',(SELECT to_jsonb(u) FROM public.forum_members u WHERE memberid=11),
        'ratings',(SELECT jsonb_agg(to_jsonb(f) ORDER BY movieid) FROM public.movie_feedback f WHERE memberid=11),
        'aspects',(SELECT jsonb_agg(to_jsonb(a) ORDER BY movieid,reasonid) FROM public.movie_feedback_aspects a WHERE memberid=11),
        'film7369_people',(SELECT jsonb_agg(jsonb_build_object('peopleid',p.peopleid,'display_name',p.display_name,
            'first_name',p.first_name,'surname',p.surname,'role',c.credited_as,
            'aliases',(SELECT jsonb_agg(alias ORDER BY alias) FROM public.people_aliases a WHERE a.peopleid=p.peopleid))
            ORDER BY c.credited_as,p.peopleid) FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=7369),
        'related_credits',(SELECT jsonb_agg(to_jsonb(c) ORDER BY peopleid,credited_as,movieid) FROM public.credits c
            WHERE c.peopleid IN(SELECT peopleid FROM public.credits WHERE movieid=7369)),
        'catalog_movies',(SELECT count(*) FROM public.movies),
        'removed_rating_movie',(SELECT to_jsonb(m) FROM public.movies m WHERE movieid=2921));
    COPY user_aspect_preflight TO 'E:/chatgpt/database/project2/data/task3_user_aspect_input_20261206/preflight.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$inspect_user_aspect_input$;
