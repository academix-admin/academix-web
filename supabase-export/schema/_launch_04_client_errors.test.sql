SELECT pg_temp.as_user(1);
DO $t$
DECLARE e client_error_table; i int;
BEGIN
  FOR i IN 1..5 LOOP PERFORM report_client_error('web', 'v1', '/main', 'Cannot read name of player ada@example.com 08031234567', E'Error\n at page.tsx:1', 'Chrome'); END LOOP;
  PERFORM pg_temp.as_user(2);
  PERFORM report_client_error('web', 'v2', '/main', 'Cannot read name of player ada@example.com 08031234567', E'Error\n at page.tsx:1', 'Chrome');
  SELECT * INTO e FROM client_error_table;
  ASSERT (SELECT count(*) FROM client_error_table) = 1 AND e.times = 6 AND cardinality(e.people) = 2, 'the same failure is one row: ' || e::text;
  ASSERT e.message NOT LIKE '%ada@%' AND e.message NOT LIKE '%0803%', 'nothing personal is kept: ' || e.message;
  ASSERT e.app_version = 'v2', 'the newest version that shows it';
  PERFORM report_client_error('desktop', 'v1', '/', 'x'); PERFORM report_client_error('web', 'v1', '/', '');
  ASSERT (SELECT count(*) FROM client_error_table) = 1, 'unknown apps and empty reports are ignored';
  FOR i IN 1..600 LOOP PERFORM report_client_error('ios', 'v1', 'p' || i, 'e'); END LOOP;
  ASSERT (SELECT count(*) FROM client_error_table WHERE app = 'ios') = 500, 'a flood stops at 500 a day';
  ASSERT has_function_privilege('anon', 'public.report_client_error(text,text,text,text,text,text)', 'EXECUTE') AND NOT has_table_privilege('anon', 'public.client_error_table', 'SELECT'), 'anyone reports, nobody reads';
END $t$;
