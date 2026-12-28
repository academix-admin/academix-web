-- schema:   public
-- function: tell_desk(p_state text, p_after jsonb, p_find text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_desk(p_state text DEFAULT 'open'::text, p_after jsonb DEFAULT NULL::jsonb, p_find text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v_items jsonb; v_at timestamptz := (p_after ->> 'at')::timestamptz; v_id uuid := (p_after ->> 'id')::uuid; v_ids uuid[]; v_find text := lower(btrim(coalesce(p_find, ''), ' #@')); v_more boolean;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  IF v_find <> '' THEN
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE (v_find ~ '^\d{1,15}$' AND tell_no = v_find::bigint) OR users_id = (SELECT users_id FROM users_table WHERE lower(users_username) = v_find LIMIT 1) ORDER BY last_at DESC, tell_id DESC LIMIT 30);
  ELSIF p_state = 'done' THEN
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE state = 'done' AND (p_after IS NULL OR (last_at, tell_id) < (v_at, v_id)) ORDER BY last_at DESC, tell_id DESC LIMIT 31);
  ELSIF p_state = 'mine' THEN
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE taken_by = v_me AND state <> 'done' AND (p_after IS NULL OR (last_at, tell_id) < (v_at, v_id)) ORDER BY last_at DESC, tell_id DESC LIMIT 31);
  ELSE
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE state = 'open' AND (p_after IS NULL OR (waits_at, tell_id) > (v_at, v_id)) ORDER BY waits_at, tell_id LIMIT 31);
  END IF;
  v_more := cardinality(v_ids) > 30; v_ids := v_ids[1:30];
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', p.tell_id, 'no', p.tell_no, 'kind', p.kind, 'state', p.state, 'at', p.last_at, 'waits', p.waits_at, 'locale', p.locale, 'stars', p.stars, 'last', _tell_last(p.tell_id, true),
      'from', CASE WHEN u.users_id IS NOT NULL THEN jsonb_build_object('name', u.users_names, 'username', u.users_username, 'image', u.users_image) END,
      'taken', CASE WHEN p.taken_by IS NOT NULL THEN jsonb_build_object('name', _help_name(p.taken_by), 'at', p.taken_at, 'me', p.taken_by = v_me) END) ORDER BY x.n), '[]')
    INTO v_items FROM unnest(v_ids) WITH ORDINALITY x(id, n) JOIN tell_us_table p ON p.tell_id = x.id LEFT JOIN users_table u ON u.users_id = p.users_id;
  RETURN jsonb_build_object('status', 'Tell.ok', 'waiting', (SELECT count(*) FROM tell_us_table WHERE state = 'open'), 'mine', (SELECT count(*) FROM tell_us_table WHERE taken_by = v_me AND state <> 'done'),
    'live', (SELECT topic FROM help_key_table), 'items', v_items,
    'next', CASE WHEN v_more THEN (SELECT jsonb_build_object('at', CASE WHEN p_state IN ('done', 'mine') THEN last_at ELSE waits_at END, 'id', tell_id) FROM tell_us_table WHERE tell_id = v_ids[30]) END);
END $function$

