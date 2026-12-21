-- schema:   public
-- function: friends_list(p_tab text, p_before timestamp with time zone, p_before_id uuid, p_search text, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
      'invited',  (SELECT count(*) FROM public.users_table u WHERE u.users_referred_id = v_me),
      -- _invite_01: what inviting has brought you.
      'earned_total', (SELECT coalesce(sum(amount), 0) FROM public.invite_earning_table WHERE inviter = v_me),
      'earned_month', (SELECT coalesce(sum(amount), 0) FROM public.invite_earning_table WHERE inviter = v_me AND created >= date_trunc('month', now())),
      'credit_total', (SELECT coalesce(sum(amount), 0) FROM public.invite_bonus_table WHERE beneficiary = v_me)));
END;
$function$

