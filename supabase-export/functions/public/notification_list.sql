-- schema:   public
-- function: notification_list(p_locale text, p_after jsonb, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.notification_list(p_locale text DEFAULT 'en'::text, p_after jsonb DEFAULT NULL::jsonb, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v_n int := least(greatest(coalesce(p_limit, 30), 1), 50);
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Notifications.sign_in', 'items', '[]'::jsonb, 'next', NULL); END IF;
  RETURN (WITH p AS (SELECT * FROM notification_table n WHERE n.users_id = v_me
                       AND (p_after IS NULL OR (n.created_at, n.notification_id) < ((p_after->>'at')::timestamptz, (p_after->>'id')::uuid))
                     ORDER BY n.created_at DESC, n.notification_id DESC LIMIT v_n)
    SELECT jsonb_build_object('status', 'Notifications.ok',
      'items', coalesce(jsonb_agg(jsonb_build_object('id', notification_id, 'kind', kind, 'at', created_at, 'read', read_at IS NOT NULL,
        'facts', CASE WHEN jsonb_typeof(facts->'topic') = 'object' THEN facts || jsonb_build_object('topic', (SELECT translation FROM translate(facts->'topic', p_locale))) ELSE facts END)
        ORDER BY created_at DESC, notification_id DESC), '[]'::jsonb),
      'next', CASE WHEN count(*) = v_n THEN (SELECT jsonb_build_object('at', created_at, 'id', notification_id) FROM p ORDER BY created_at, notification_id LIMIT 1) END)
    FROM p);
END $function$

