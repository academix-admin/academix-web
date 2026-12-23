BEGIN;
CREATE OR REPLACE FUNCTION public.growth_stats(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal', 'auth'
AS $function$
DECLARE v_since timestamptz := now() - make_interval(days => LEAST(GREATEST(COALESCE(p_days, 30), 1), 365));
        v_active int; v_new int; v_invited int; v_guests int; v_claimed int;
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Growth.not_allowed'); END IF;
  SELECT count(DISTINCT u) INTO v_active FROM (
    SELECT m.users_id AS u FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
    WHERE p.pools_created_at ~ '^\d{4}-' AND p.pools_created_at::timestamptz >= v_since
    UNION SELECT r.users_id FROM practice_round_table r WHERE r.started_at >= v_since
    UNION SELECT a.share_attempt_player FROM share_attempt_table a WHERE NOT a.share_attempt_guest AND a.share_attempt_started >= v_since
    UNION SELECT q.share_quiz_owner FROM share_quiz_table q WHERE q.share_quiz_created_at >= v_since) s;
  SELECT count(*), count(*) FILTER (WHERE users_referred_id IS NOT NULL) INTO v_new, v_invited
  FROM users_table WHERE users_created_at ~ '^\d{4}-' AND users_created_at::timestamptz >= v_since;
  SELECT count(*) INTO v_guests FROM auth.users WHERE is_anonymous AND created_at >= v_since;
  SELECT count(*) INTO v_claimed FROM share_claim_table WHERE share_claim_used >= v_since;
  RETURN jsonb_build_object(
    'status', 'Growth.ok', 'days', LEAST(GREATEST(COALESCE(p_days, 30), 1), 365),
    'active', v_active, 'new_accounts', v_new, 'invited', v_invited,
    'per_100', CASE WHEN v_active > 0 THEN round(v_invited * 100.0 / v_active, 1) ELSE 0 END,
    'guests', v_guests, 'guests_signed_up', v_claimed,
    'top', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.n DESC) FROM (
        SELECT jsonb_build_object('who', get_user_fields(u.users_referred_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                 'brought', count(*),
                 'played', count(*) FILTER (WHERE EXISTS (SELECT 1 FROM pools_members_table m WHERE m.users_id = u.users_id))) AS j,
               count(*) AS n
        FROM users_table u
        WHERE u.users_referred_id IS NOT NULL AND u.users_created_at ~ '^\d{4}-' AND u.users_created_at::timestamptz >= v_since
        GROUP BY u.users_referred_id ORDER BY count(*) DESC LIMIT 20) x), '[]'::jsonb));
END;
$function$;

REVOKE ALL ON FUNCTION public.growth_stats(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.growth_stats(integer) TO authenticated;

DO $t$ DECLARE v_admin uuid; r jsonb; BEGIN
  SELECT ut.users_id INTO v_admin FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id WHERE rt.roles_checker = 'Roles.administrator' LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  r := growth_stats(30);
  IF r->>'status' <> 'Growth.ok' THEN RAISE EXCEPTION 'TEST: %', r; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', (SELECT users_id FROM users_table WHERE users_id <> v_admin LIMIT 1), 'role', 'authenticated')::text, true);
  IF growth_stats(30)->>'status' <> 'Growth.not_allowed' THEN RAISE EXCEPTION 'TEST: a player saw growth'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK %', left(r::text, 400);
END $t$;
ROLLBACK;
