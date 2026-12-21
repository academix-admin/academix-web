-- _invite_01 ROLLBACK: the definitions of 21 Dec 2026 before it. Earnings already paid stay paid (the
-- ledger is append-only); the tables are kept for the record. Invites set back to active are not
-- failed again.
BEGIN;
CREATE OR REPLACE FUNCTION public.handle_referral_payment(p_user_id uuid, p_amount numeric, p_type text, p_status text)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    username        TEXT;
    referred_status TEXT;
    referred_id     UUID;
    expires         TIMESTAMPTZ;
    referral_bonus  NUMERIC := 300;
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    IF p_type <> 'TransactionType.top_up' THEN
        RAISE NOTICE 'handle_referral_payment: skipping type %', p_type;
        RETURN NULL;
    END IF;

    IF p_status <> 'TransactionStatus.success' THEN
        RAISE NOTICE 'handle_referral_payment: skipping status %', p_status;
        RETURN NULL;
    END IF;

    SELECT ut.users_referred_id, ut.users_referred_status, ut.users_username
    INTO   referred_id, referred_status, username
    FROM   users_table ut
    WHERE  ut.users_id = p_user_id;

    IF referred_id IS NULL OR username IS NULL THEN
        RAISE NOTICE 'handle_referral_payment: user % has no referral', p_user_id;
        RETURN NULL;
    END IF;

    IF referred_status NOT IN ('Referral.active') THEN
        RAISE NOTICE 'handle_referral_payment: status % does not qualify', referred_status;
        RETURN NULL;
    END IF;

    IF p_amount < 1000 THEN
        UPDATE users_table
        SET users_referred_status = 'Referral.failed'
        WHERE users_id = p_user_id;

        RAISE NOTICE 'handle_referral_payment: amount % below minimum threshold of 1000', p_amount;
        RETURN NULL;
    END IF;

    expires := NOW() + INTERVAL '24 hours';

    INSERT INTO redeem_code_table (
        redeem_code_value,
        redeem_code_amount,
        redeem_code_description,
        redeem_code_expires,
        redeem_code_limit,
        users_id,
        redeem_code_source        
    ) VALUES (
        upper(username),
        referral_bonus,
        'REFERRAL BONUS',
        expires,
        1,
        referred_id,
        'REFERRAL'
    );

    UPDATE users_table
    SET users_referred_status = 'Referral.completed'
    WHERE users_id = p_user_id;

    RETURN expires;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'handle_referral_payment error for user %: %', p_user_id, SQLERRM;
        RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.gamify_pool_quiz(p_pool_id uuid, jwt_token text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results JSONB[]; 
  result JSONB;
  member UUID;
  member_id UUID;
  member_rank INT;
  member_category TEXT;
  pool_data RECORD;
BEGIN

    SELECT * INTO pool_data FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;
    
    IF NOT FOUND OR pool_data.pools_paid_at IS NULL OR pool_data.pools_gamified_at IS NOT NULL THEN 
      RETURN;
    END IF;
     
    -- Get all members 
    SELECT array_agg(
      jsonb_build_object(
        'users_id', pmt.users_id,
        'member_id',pmt.pools_members_id,
        'rank', pmt.pools_members_rank,
        'category',pmt.pools_members_category
      )                    
    ) INTO results
    FROM pools_members_table pmt
    WHERE pmt.pools_id = p_pool_id;

    -- _results_02: a pool with no members is just marked (array_length of an empty array is NULL).
    FOR i IN 1..COALESCE(array_length(results, 1), 0) LOOP
      result := results[i];
      member_id := (result->>'member_id')::UUID;
      member := (result->>'users_id')::UUID;
      member_rank := (result->>'rank')::INT;  
      member_category := (result->>'category')::TEXT;


      -- _results_02: missions and achievements in this transaction (they were fire-and-forget
      -- async_rpc calls, and the pool was marked gamified whether or not they landed). Progress is
      -- no longer sent: get_user_engagement reads the quiz records (_results_01).
      PERFORM public.apply_mission_progress(
            member,
            jsonb_build_object('types', to_jsonb(array['MissionType.first_quiz']))
      );
      PERFORM public.apply_achievements_progress(
            member,
            jsonb_build_object(
              'types', to_jsonb(array['AchievementType.first_top']),
              'rank_category', member_category
            )
      );

    END LOOP;

    -- Mark pool as gamified
    UPDATE pools_table 
    SET pools_gamified_at = clock_timestamp()
    WHERE pools_id = pool_data.pools_id;

    RETURN;
END;
$function$;

CREATE OR REPLACE FUNCTION public._friend_row(p_me uuid, p_other uuid, p_status text, p_requested_by uuid, p_since timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'users_id', u.users_id,
    'names', u.users_names,
    'username', u.users_username,
    'image', u.users_image,
    'status', p_status,                                  -- active | pending | none
    'incoming', p_status = 'pending' AND p_requested_by <> p_me,
    'since', p_since,
    'source', p_source,
    'invited_by_me', u.users_referred_id = p_me,
    'invited_me', me.users_referred_id = u.users_id,
    'invite_status', CASE WHEN u.users_referred_id = p_me THEN u.users_referred_status END)
  FROM public.users_table u, public.users_table me
  WHERE u.users_id = p_other AND me.users_id = p_me
$function$;

CREATE OR REPLACE FUNCTION public.friends_list(p_tab text DEFAULT 'friends'::text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id uuid DEFAULT NULL::uuid, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 50));
  v_search text := nullif(btrim(coalesce(p_search, '')), '');
  v_rows jsonb;
  v_more boolean;
BEGIN
  WITH mine AS (
    SELECT CASE WHEN f.friend_low = v_me THEN f.friend_high ELSE f.friend_low END AS other, f.*
      FROM public.friend_table f
     WHERE v_me IN (f.friend_low, f.friend_high)
  ),
  played AS (
    -- People with accounts who played my shared quizzes, and makers of the quizzes I played.
    SELECT a.share_attempt_player AS other, max(a.share_attempt_started) AS at
      FROM public.share_attempt_table a
      JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
     WHERE q.share_quiz_owner = v_me AND NOT a.share_attempt_guest AND a.share_attempt_player <> v_me
     GROUP BY a.share_attempt_player
    UNION ALL
    SELECT q.share_quiz_owner, max(a.share_attempt_started)
      FROM public.share_attempt_table a
      JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
     WHERE a.share_attempt_player = v_me AND q.share_quiz_owner <> v_me
     GROUP BY q.share_quiz_owner
  ),
  picked AS (
    SELECT m.other, coalesce(m.friend_since, m.friend_created) AS at, m.friend_status AS status,
           m.friend_requested_by AS requested_by, m.friend_since AS since, m.friend_source AS source,
           CASE WHEN m.friend_requested_by <> v_me THEN 0 ELSE 1 END AS rank_group
      FROM mine m
     WHERE (p_tab = 'friends' AND m.friend_status = 'active')
        OR (p_tab = 'requests' AND m.friend_status = 'pending')
    UNION ALL
    SELECT p.other, max(p.at), 'none', NULL::uuid, NULL::timestamptz, NULL::text, 0
      FROM played p
     WHERE p_tab = 'suggested'
       AND NOT EXISTS (SELECT 1 FROM mine m WHERE m.other = p.other)
       AND EXISTS (SELECT 1 FROM public.users_table u WHERE u.users_id = p.other)
     GROUP BY p.other
  ),
  page AS (
    SELECT pk.*
      FROM picked pk
      JOIN public.users_table u ON u.users_id = pk.other
     WHERE (v_search IS NULL OR u.users_names ILIKE '%' || v_search || '%' OR u.users_username ILIKE '%' || v_search || '%')
       AND (p_before IS NULL OR (pk.at, pk.other) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
     ORDER BY pk.rank_group, pk.at DESC, pk.other DESC
     LIMIT v_limit + 1
  ),
  numbered AS (
    SELECT page.*, row_number() OVER (ORDER BY rank_group, at DESC, other DESC) AS rn FROM page
  )
  SELECT coalesce(jsonb_agg(public._friend_row(v_me, other, status, requested_by, since, source) || jsonb_build_object('at', at)
                            ORDER BY rn) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM numbered;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'more', coalesce(v_more, false),
    'counts', jsonb_build_object(
      'friends',  (SELECT count(*) FROM public.friend_table f WHERE v_me IN (f.friend_low, f.friend_high) AND f.friend_status = 'active'),
      'requests', (SELECT count(*) FROM public.friend_table f WHERE v_me IN (f.friend_low, f.friend_high) AND f.friend_status = 'pending' AND f.friend_requested_by <> v_me),
      'invited',  (SELECT count(*) FROM public.users_table u WHERE u.users_referred_id = v_me)));
END;
$function$;

DROP FUNCTION IF EXISTS public.apply_invite_progress(uuid);
DROP FUNCTION IF EXISTS public._invite_credit(uuid, numeric, text, timestamptz);
DROP FUNCTION IF EXISTS public._invite_rules();
COMMIT;
