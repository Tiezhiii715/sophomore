-- Task 1: current positive/negative feedback from forum users on movies.
-- Execute the complete DO statement in project2.
DO $create_movie_feedback$
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF to_regclass('public.movie_feedback') IS NOT NULL THEN
        RAISE EXCEPTION 'movie_feedback already exists; inspect it before recreating';
    END IF;
    CREATE TABLE public.movie_feedback (
        memberid integer NOT NULL,
        movieid integer NOT NULL,
        liked boolean NOT NULL,
        CONSTRAINT movie_feedback_pkey PRIMARY KEY (memberid,movieid),
        CONSTRAINT movie_feedback_memberid_fkey FOREIGN KEY (memberid)
            REFERENCES public.forum_members(memberid),
        CONSTRAINT movie_feedback_movieid_fkey FOREIGN KEY (movieid)
            REFERENCES public.movies(movieid)
    );
    COMMENT ON TABLE public.movie_feedback IS
        'Current user/movie feedback: true = like, false = dislike; no row = no expressed preference.';
    COMMENT ON COLUMN public.movie_feedback.memberid IS 'User from forum_members; one current preference per user/movie pair.';
    COMMENT ON COLUMN public.movie_feedback.movieid IS 'Movie from movies.';
    COMMENT ON COLUMN public.movie_feedback.liked IS 'Required explicit choice: true = like, false = dislike. No default.';
END
$create_movie_feedback$;
