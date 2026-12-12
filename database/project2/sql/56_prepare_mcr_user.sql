-- Create/reuse an empty local forum user and inspect the eight rated titles.
DO $prepare_mcr_user$
DECLARE v_memberid integer; v_created boolean:=false;
BEGIN
    IF current_database()<>'project2' THEN RAISE EXCEPTION 'Expected project2'; END IF;
    LOCK TABLE public.forum_members IN SHARE ROW EXCLUSIVE MODE;
    SELECT memberid INTO v_memberid FROM public.forum_members WHERE name='mcr';
    IF v_memberid IS NULL THEN
        SELECT coalesce(max(memberid),0)+1 INTO v_memberid FROM public.forum_members;
        INSERT INTO public.forum_members(memberid,name,registered) VALUES(v_memberid,'mcr',DATE '2026-12-06');
        v_created:=true;
    END IF;
    CREATE TEMP TABLE mcr_film_lookup ON COMMIT DROP AS
    SELECT t.sample_no,t.chinese_title,t.release_year,t.tmdb_id,m.movieid,m.title,m.country,m.year_released,
        (SELECT jsonb_agg(to_jsonb(c)||jsonb_build_object('person_name',p.display_name) ORDER BY c.credited_as,c.peopleid)
            FROM public.credits c JOIN public.people p USING(peopleid) WHERE c.movieid=m.movieid) AS credits
    FROM (VALUES(2,'泰坦尼克号',1997,'597'),(5,'龙猫',1988,'8392'),(6,'机器人总动员',2008,'10681'),
        (9,'乱世佳人',1939,'770'),(11,'摔跤吧！爸爸',2016,'360814'),(15,'星球大战',1977,'11'),
        (21,'流浪地球',2019,'535167'),(22,'寻梦环游记',2017,'354912')) t(sample_no,chinese_title,release_year,tmdb_id)
    LEFT JOIN public.movie_external_ids e ON e.source='tmdb' AND e.external_id=t.tmdb_id
    LEFT JOIN public.movies m ON m.movieid=e.movieid AND m.year_released=t.release_year;
    CREATE TEMP TABLE mcr_user_preflight(payload jsonb) ON COMMIT DROP;
    INSERT INTO mcr_user_preflight SELECT jsonb_build_object('member',(SELECT to_jsonb(u) FROM public.forum_members u WHERE memberid=v_memberid),
        'created',v_created,'existing_rating_count',(SELECT count(*) FROM public.movie_feedback WHERE memberid=v_memberid),
        'films',(SELECT jsonb_agg(to_jsonb(f) ORDER BY sample_no) FROM mcr_film_lookup f),
        'possible_wandering_earth',(SELECT jsonb_agg(to_jsonb(m)||jsonb_build_object('aliases',
            (SELECT jsonb_agg(title) FROM public.alt_titles a WHERE a.movieid=m.movieid)))
            FROM public.movies m WHERE m.year_released=2019 AND (m.country='cn' OR m.title ILIKE '%wander%'
              OR EXISTS(SELECT 1 FROM public.alt_titles a WHERE a.movieid=m.movieid AND (a.title ILIKE '%wandering earth%' OR a.title LIKE '%流浪地球%')))));
    COPY mcr_user_preflight TO 'E:/chatgpt/database/project2/data/task3_mcr_20261206/preflight.csv'
        WITH(FORMAT csv,HEADER true,ENCODING 'UTF8');
END
$prepare_mcr_user$;
