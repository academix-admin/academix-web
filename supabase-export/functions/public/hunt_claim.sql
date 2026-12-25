-- schema:   public
-- function: hunt_claim(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.hunt_claim(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); k hunt_code_table; h hunt_table; v_code jsonb; v_wrong int;
        v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'hunt_wrong_per_hour')::int, 10);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Hunt.not_signed_in'); END IF;
  SELECT count(*) INTO v_wrong FROM hunt_guess_table WHERE users_id = v_user AND NOT ok AND guessed_at > now() - interval '1 hour';
  IF v_wrong >= v_cap THEN RETURN jsonb_build_object('status', 'Hunt.slow_down'); END IF;
  SELECT c.* INTO k FROM hunt_code_table c JOIN hunt_table t ON t.hunt_id = c.hunt_id
   WHERE c.code_hash = public._hunt_hash(p_code) AND t.status = 'live' AND t.starts_at <= now() AND (t.ends_at IS NULL OR t.ends_at > now())
   FOR UPDATE OF c;
  IF NOT FOUND THEN
    INSERT INTO hunt_guess_table (users_id, ok) VALUES (v_user, false);
    RETURN jsonb_build_object('status', 'Hunt.wrong', 'tries_left', GREATEST(v_cap - v_wrong - 1, 0));
  END IF;
  INSERT INTO hunt_guess_table (users_id, ok) VALUES (v_user, true);
  IF EXISTS (SELECT 1 FROM hunt_find_table WHERE hunt_code_id = k.hunt_code_id AND users_id = v_user) THEN RETURN jsonb_build_object('status', 'Hunt.already'); END IF;
  IF NOT public._can_earn(v_user) THEN RETURN jsonb_build_object('status', 'Hunt.phone_needed'); END IF;
  IF k.finds >= k.max_finds THEN RETURN jsonb_build_object('status', 'Hunt.all_found'); END IF;
  SELECT * INTO h FROM hunt_table WHERE hunt_id = k.hunt_id FOR UPDATE;
  IF h.budget - h.spent < k.reward THEN RETURN jsonb_build_object('status', 'Hunt.all_found'); END IF;
  v_code := public._play_credit(v_user, k.reward, 'HUNT', now() + interval '30 days', 'HUNT');
  IF v_code IS NULL THEN RETURN jsonb_build_object('status', 'Hunt.pot_empty'); END IF;
  INSERT INTO hunt_find_table (hunt_code_id, users_id, reward, redeem_code_id) VALUES (k.hunt_code_id, v_user, k.reward, (v_code->>'redeem_code_id')::uuid);
  UPDATE hunt_code_table SET finds = finds + 1 WHERE hunt_code_id = k.hunt_code_id;
  UPDATE hunt_table SET spent = spent + k.reward, updated_at = now() WHERE hunt_id = h.hunt_id;
  RETURN jsonb_build_object('status', 'Hunt.found', 'reward', k.reward, 'hunt', h.title, 'hint', k.hint);
END $function$

