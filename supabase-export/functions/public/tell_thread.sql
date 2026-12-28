-- schema:   public
-- function: tell_thread(p_tell uuid, p_before bigint)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_thread(p_tell uuid, p_before bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_mine boolean; v_lines jsonb;
BEGIN
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell;
  v_mine := coalesce(v.users_id = v_me, false);
  IF v.tell_id IS NULL OR NOT (v_mine OR _is_help_agent(v_me)) THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v_mine AND _tell_new(v) THEN UPDATE tell_us_table SET seen_at = now() WHERE tell_id = p_tell; END IF;
  SELECT jsonb_agg(_tell_line(l, NOT v_mine) ORDER BY l.line_id) INTO v_lines FROM (SELECT * FROM tell_us_line_table WHERE tell_id = p_tell AND (NOT v_mine OR NOT note) AND (p_before IS NULL OR line_id < p_before) ORDER BY line_id DESC LIMIT 41) l;
  v_lines := coalesce(v_lines, '[]');
  RETURN jsonb_build_object('status', 'Tell.ok', 'id', v.tell_id, 'no', v.tell_no, 'kind', v.kind, 'state', v.state, 'stars', v.stars, 'at', v.last_at, 'mine', v_mine,
      'more', jsonb_array_length(v_lines) > 40, 'lines', CASE WHEN jsonb_array_length(v_lines) > 40 THEN v_lines - 0 ELSE v_lines END,
      'agent', (SELECT jsonb_build_object('name', _help_name(u.users_id), 'image', u.users_image, 'on', coalesce(a.on_duty AND a.seen_at > now() - interval '15 minutes', false), 'me', u.users_id = v_me) FROM users_table u LEFT JOIN help_agent_table a USING (users_id) WHERE u.users_id = v.taken_by),
      'payment', (SELECT jsonb_build_object('id', t.transaction_id, 'type', t.transaction_type, 'reference', t.transaction_sender_reference, 'coins', CASE WHEN t.transaction_type = 'TransactionType.top_up' THEN t.transaction_receiver_amount ELSE abs(t.transaction_sender_amount) END, 'sender', t.transaction_sender_status, 'receiver', t.transaction_receiver_status, 'at', t.transaction_created_at) FROM transaction_table t WHERE t.transaction_id = v.about))
    || CASE WHEN v_mine THEN '{}' ELSE jsonb_build_object('place', v.place, 'device', v.device, 'locale', v.locale, 'email', v.reply_email, 'since', v.created_at,
      'from', (SELECT jsonb_build_object('name', u.users_names, 'username', u.users_username, 'image', u.users_image) FROM users_table u WHERE u.users_id = v.users_id)) END;
END $function$

