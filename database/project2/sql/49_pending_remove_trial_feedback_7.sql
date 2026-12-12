-- Prepared only; requires action-time UI deletion confirmation.
-- Remove user 11's rating of movie 2921, NOT the catalog movie or other users.
DO $remove_trial_feedback_7$
DECLARE v_children integer; v_ratings integer;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.forum_members WHERE memberid=11 AND name='p2_user_trial_01') THEN
        RAISE EXCEPTION 'Unexpected user';
    END IF;
    IF NOT EXISTS(SELECT 1 FROM public.movies WHERE movieid=2921 AND year_released=1994) THEN
        RAISE EXCEPTION 'Unexpected catalog movie';
    END IF;
    DELETE FROM public.movie_feedback_aspects WHERE memberid=11 AND movieid=2921;
    GET DIAGNOSTICS v_children=ROW_COUNT;
    DELETE FROM public.movie_feedback WHERE memberid=11 AND movieid=2921;
    GET DIAGNOSTICS v_ratings=ROW_COUNT;
    IF v_children<>1 OR v_ratings<>1 THEN RAISE EXCEPTION 'Unexpected row counts; changes rolled back'; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.movies WHERE movieid=2921) THEN RAISE EXCEPTION 'Catalog movie missing'; END IF;
END
$remove_trial_feedback_7$;
