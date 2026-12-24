-- schema:   public
-- function: apply_level_credit(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.apply_level_credit(p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_rules jsonb := public._level_credit_rules();
  v_per   numeric := (public._level_credit_rules()->>'per_level')::numeric;
  v_level int;
  v_last  int;
  v_code  jsonb;
  v_n     int := 0;
BEGIN
  IF p_user IS NULL OR v_per <= 0 THEN
    RETURN 0;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('level_credit:' || p_user::text));
  v_level := public._user_level(p_user);
  SELECT COALESCE(MAX(level), 1) INTO v_last FROM level_credit_table WHERE users_id = p_user;
  FOR l IN (v_last + 1)..v_level LOOP
    v_code := public._play_credit(p_user, l * v_per, 'LEVEL', now() + (v_rules->>'days')::int * INTERVAL '1 day', 'LEVEL');
    EXIT WHEN v_code IS NULL;   -- _treasury_03: the level pot is empty; this level pays when it refills
    INSERT INTO level_credit_table (users_id, level, amount, redeem_code_id)
    VALUES (p_user, l, l * v_per, (v_code->>'redeem_code_id')::uuid);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;
