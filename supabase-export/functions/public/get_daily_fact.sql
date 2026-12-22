-- schema:   public
-- function: get_daily_fact(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_daily_fact(p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  WITH active AS (
    SELECT f.*, row_number() OVER (ORDER BY f.daily_fact_number) - 1 AS i, count(*) OVER () AS n
    FROM daily_fact_table f WHERE f.daily_fact_active
  )
  SELECT COALESCE((
    SELECT jsonb_build_object(
      'status', 'DailyFact.ready',
      'daily_fact_id', a.daily_fact_id,
      'daily_fact_number', a.daily_fact_number,
      'daily_fact_text', (SELECT translation FROM translate(a.daily_fact_identity, p_locale)),
      'daily_fact_topic', (SELECT translation FROM translate(a.daily_fact_topic, p_locale)),
      'daily_fact_date', to_char(CURRENT_DATE, 'YYYY-MM-DD'))
    FROM active a
    WHERE a.i = ((CURRENT_DATE - DATE '2026-01-01') % a.n)
  ), jsonb_build_object('status', 'DailyFact.none'))
$function$

