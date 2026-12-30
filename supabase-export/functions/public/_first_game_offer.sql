-- schema:   public
-- function: _first_game_offer(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._first_game_offer(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE u record; s record; v_kind text; v_amount numeric; v_pot numeric;
        c jsonb := (SELECT jsonb_object_agg(config_key, config_value) FROM platform_config_table WHERE config_key LIKE 'first_game%');
BEGIN
  IF p_user IS NULL OR NOT _first_game_on() THEN RETURN jsonb_build_object('status', 'First.none'); END IF;
  SELECT users_id, users_referred_id, nullif(regexp_replace(coalesce(users_phone, ''), '\D', '', 'g'), '') AS phone INTO u FROM users_table WHERE users_id = p_user;
  -- Not for guests, under 18s (paid games are for adults), anyone who had it, or anyone who has already played a paid game.
  IF u.users_id IS NULL OR NOT _share_is_adult(p_user) OR EXISTS (SELECT 1 FROM first_game_table WHERE users_id = p_user)
     OR EXISTS (SELECT 1 FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id JOIN challenge_table ch ON ch.challenge_id = p.challenge_id
                 WHERE m.users_id = p_user AND ch.challenge_price > 0) THEN
    RETURN jsonb_build_object('status', 'First.none');
  END IF;
  IF u.phone IS NULL OR NOT _can_earn(p_user) THEN RETURN jsonb_build_object('status', 'First.phone_needed'); END IF;
  IF EXISTS (SELECT 1 FROM first_game_table f WHERE f.phone = u.phone) THEN RETURN jsonb_build_object('status', 'First.none'); END IF;
  v_kind := CASE WHEN u.users_referred_id IS NOT NULL AND u.users_referred_id <> p_user THEN 'free' ELSE 'half' END;
  -- The same phone or computer as someone who had it in the last 30 days: half, never free, so a second account must pay its way.
  IF v_kind = 'free' THEN
    SELECT host(x.ip)::text AS ip, x.user_agent INTO s FROM auth.sessions x WHERE x.id = nullif(auth.jwt()->>'session_id', '')::uuid AND x.user_id = p_user;
    IF EXISTS (SELECT 1 FROM first_game_table f WHERE f.claimed_at > now() - interval '30 days' AND f.ip = s.ip AND f.user_agent = s.user_agent) THEN v_kind := 'half'; END IF;
  END IF;
  v_amount := (c->>('first_game_' || v_kind))::numeric;
  SELECT balance INTO v_pot FROM credit_pot_table WHERE pot = 'promo';
  IF coalesce(v_pot, 0) < v_amount
     OR (SELECT count(*) FROM first_game_table WHERE claimed_at >= date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos') >= (c->>'first_game_daily')::int THEN
    RETURN jsonb_build_object('status', 'First.later');
  END IF;
  RETURN jsonb_build_object('status', 'First.ok', 'kind', v_kind, 'amount', v_amount, 'days', (c->>'first_game_days')::int);
END $function$

