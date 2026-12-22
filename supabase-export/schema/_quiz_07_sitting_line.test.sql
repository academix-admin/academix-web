-- _quiz_07 TEST (dry run): as a player with a finished game and a live sitting.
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

DO $test$
DECLARE v_u uuid; v_s uuid := gen_random_uuid(); r jsonb; r2 jsonb; n int;
BEGIN
  SELECT m.users_id INTO v_u FROM pools_members_table m JOIN pools_table p USING (pools_id)
  WHERE p.pools_completed_at ~ '^\d{4}-' ORDER BY p.pools_completed_at::timestamptz DESC LIMIT 1;
  SELECT count(*) INTO n FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE m.users_id = v_u AND p.pools_completed_at ~ '^\d{4}-\d{2}-\d{2}' AND p.pools_completed_at::timestamptz >= now() - INTERVAL '36 hours';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_u, 'role', 'authenticated', 'session_id', v_s)::text, true);
  r := my_sitting('en', now() - INTERVAL '40 hours');
  IF r->>'status' <> 'Sitting.ok' OR (r->>'played_today')::int <> n OR r->'sitting' <> 'null'::jsonb THEN RAISE EXCEPTION 'TEST: no sitting %', r; END IF;
  PERFORM play_grant_issue(v_u, v_s);
  PERFORM play_grant_record(v_u, v_s, (SELECT challenge_id FROM challenge_table WHERE challenge_price > 0 ORDER BY challenge_price LIMIT 1));
  r2 := my_sitting('en', NULL);
  IF (r2->'sitting'->>'games_left')::int <> 4 THEN RAISE EXCEPTION 'TEST: sitting %', r2; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_u, 'role', 'authenticated', 'session_id', gen_random_uuid())::text, true);
  IF my_sitting('en', NULL)->'sitting' <> 'null'::jsonb THEN RAISE EXCEPTION 'TEST: another session saw the sitting'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK played=% games_left=% coins_left=%', r->>'played_today', r2->'sitting'->>'games_left', r2->'sitting'->>'coins_left';
END
$test$;
ROLLBACK;
