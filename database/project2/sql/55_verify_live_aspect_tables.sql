-- Live proof on the current connection; also identifies database/server/schema.
SELECT current_database() AS database_name,current_schema() AS current_schema,
       inet_server_addr() AS server_address,inet_server_port() AS server_port,
       'public.feedback_aspects' AS table_name,count(*) AS rows
FROM public.feedback_aspects
UNION ALL
SELECT current_database(),current_schema(),inet_server_addr(),inet_server_port(),
       'public.movie_feedback_aspects',count(*)
FROM public.movie_feedback_aspects WHERE memberid=11;
