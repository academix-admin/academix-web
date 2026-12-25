-- schema:   public
-- function: first_game_claim()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.first_game_claim()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); o jsonb; v_code jsonb; v_exp timestamptz;
BEGIN
  IF v_user IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'First.none'); END IF;
  -- One at a time, so the daily number and "one each" hold when many claim together.
  PERFORM pg_advisory_xact_lock(hashtext('first_game'));
  o := _first_game_offer(v_user);
  IF o->>'status' <> 'First.ok' THEN RETURN o; END IF;
  v_exp := now() + (o->>'days')::int * interval '1 day';
  v_code := _play_credit(v_user, (o->>'amount')::numeric, 'FIRST GAME', v_exp, 'FIRST');
  IF v_code IS NULL THEN RETURN jsonb_build_object('status', 'First.later'); END IF;
  INSERT INTO first_game_table (users_id, kind, amount, redeem_code_id, phone, ip, user_agent)
  SELECT v_user, o->>'kind', (o->>'amount')::numeric, (v_code->>'redeem_code_id')::uuid, regexp_replace(u.users_phone, '\D', '', 'g'), host(x.ip)::text, x.user_agent
    FROM users_table u LEFT JOIN auth.sessions x ON x.id = nullif(auth.jwt()->>'session_id', '')::uuid AND x.user_id = v_user WHERE u.users_id = v_user;
  RETURN o || jsonb_build_object('status', 'First.given', 'expires', v_exp);
END $function$

