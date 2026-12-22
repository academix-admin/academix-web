-- _quiz_07_sitting_line: the sitting on the result (5.4d step 4).
BEGIN;
CREATE OR REPLACE FUNCTION public.my_sitting(p_locale text, p_day_start timestamptz DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_session uuid;
  v_rules jsonb := public._play_grant_rules();
  v_day timestamptz;
  v_played int;
  v_grant play_grant_table;
  v_left int;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Sitting.sign_in');
  END IF;
  -- The start of the player's own day (the client knows its clock); never more than 36 hours back.
  v_day := LEAST(now(), GREATEST(COALESCE(p_day_start, date_trunc('day', now())), now() - INTERVAL '36 hours'));
  SELECT count(*) INTO v_played
  FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
  WHERE m.users_id = v_user AND p.pools_completed_at ~ '^\d{4}-\d{2}-\d{2}' AND p.pools_completed_at::timestamptz >= v_day;  -- the column is text

  BEGIN
    v_session := NULLIF(auth.jwt()->>'session_id', '')::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    v_session := NULL;
  END;
  IF v_session IS NOT NULL THEN
    SELECT * INTO v_grant FROM play_grant_table WHERE session_id = v_session AND users_id = v_user AND expires_at > now();
  END IF;
  v_left := CASE WHEN v_grant.session_id IS NULL THEN 0 ELSE GREATEST(0, (v_rules->>'games')::int - v_grant.games) END;

  RETURN jsonb_build_object(
    'status', 'Sitting.ok',
    'played_today', v_played,
    'sitting', CASE WHEN v_left > 0 THEN jsonb_build_object(
        'games_left', v_left,
        'coins_left', GREATEST(0, (v_rules->>'coins')::numeric - v_grant.spent),
        'ends_at', v_grant.expires_at) END);
END;
$function$;
REVOKE ALL ON FUNCTION public.my_sitting(text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_sitting(text, timestamptz) TO authenticated;
COMMIT;
