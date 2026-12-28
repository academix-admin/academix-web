-- schema:   public
-- function: help_person(p_tell uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_person(p_tell uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v tell_us_table; u users_table;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell;
  IF v.users_id IS NULL THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by IS DISTINCT FROM v_me THEN RETURN '{"status": "Tell.take_first"}'; END IF;
  SELECT * INTO u FROM users_table WHERE users_id = v.users_id;
  INSERT INTO help_look_table (agent_id, users_id, tell_id) VALUES (v_me, v.users_id, p_tell);
  RETURN jsonb_build_object('status', 'Tell.ok', 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'verified', u.users_verified, 'joined', u.users_created_at,
    'email', regexp_replace(u.users_email, '^(.{1,2})[^@]*', '\1***'), 'phone', CASE WHEN char_length(u.users_phone) > 6 THEN '*** ' || right(u.users_phone, 4) END,
    'country', (SELECT country_identity FROM country_table c WHERE c.country_id = u.country_id), 'role', (SELECT roles_identity FROM roles_table r WHERE r.roles_id = u.roles_id),
    'told', (SELECT count(*) FROM tell_us_table WHERE users_id = u.users_id),
    'balance', CASE WHEN _is_examiner(v_me) THEN (SELECT users_balance_amount FROM personal.users_balance_table b WHERE b.users_id = u.users_id LIMIT 1) END,
    'payments', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.transaction_id, 'type', x.transaction_type, 'reference', x.transaction_sender_reference, 'coins', CASE WHEN x.transaction_type = 'TransactionType.top_up' THEN x.transaction_receiver_amount ELSE abs(x.transaction_sender_amount) END, 'sender', x.transaction_sender_status, 'receiver', x.transaction_receiver_status, 'at', x.transaction_created_at) ORDER BY x.sort_created_id DESC), '[]')
       FROM (SELECT t.* FROM transaction_table t WHERE t.payment_profile_sender_id IN (SELECT payment_profile_id FROM payment_profile_table WHERE users_id = u.users_id) OR t.payment_profile_receiver_id IN (SELECT payment_profile_id FROM payment_profile_table WHERE users_id = u.users_id) ORDER BY t.sort_created_id DESC LIMIT 5) x));
END $function$

