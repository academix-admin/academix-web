-- schema:   public
-- function: tell_us_mine(p_after jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_us_mine(p_after jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH page AS (SELECT t AS v, t.last_at, t.tell_id FROM tell_us_table t WHERE users_id = auth.uid()
      AND (p_after IS NULL OR (last_at, tell_id) < ((p_after ->> 'at')::timestamptz, (p_after ->> 'id')::uuid)) ORDER BY last_at DESC, tell_id DESC LIMIT 21),
  shown AS (SELECT * FROM page ORDER BY last_at DESC, tell_id DESC LIMIT 20)
  SELECT jsonb_build_object('items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', tell_id, 'no', (v).tell_no, 'kind', (v).kind, 'state', (v).state, 'at', last_at, 'new', _tell_new(v), 'last', _tell_last(tell_id, false)) ORDER BY last_at DESC, tell_id DESC) FROM shown), '[]'),
    'next', CASE WHEN (SELECT count(*) FROM page) > 20 THEN (SELECT jsonb_build_object('at', last_at, 'id', tell_id) FROM shown ORDER BY last_at, tell_id LIMIT 1) END) $function$

