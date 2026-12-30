-- schema:   public
-- function: money_watch_desk()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.money_watch_desk()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Watch.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Watch.ok', 'ran', (SELECT ran_at FROM money_watch_run_table), 'late', NOT EXISTS (SELECT 1 FROM money_watch_run_table WHERE ran_at > now() - interval '2 hours'),
    'n', (SELECT count(*) FROM money_watch_table WHERE ended_at IS NULL AND known_at IS NULL),
    'open', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, ref, measure, facts, first_at AS since FROM money_watch_table WHERE ended_at IS NULL AND known_at IS NULL ORDER BY first_at DESC, kind, ref LIMIT 50) x), '[]'),
    'backup', (SELECT jsonb_build_object('at', at, 'bytes', bytes) FROM backup_run_table ORDER BY at DESC LIMIT 1));
END $function$

