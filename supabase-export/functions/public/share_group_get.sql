-- schema:   public
-- function: share_group_get(p_group_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_group_get(p_group_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a group for its owner and members: its quizzes (newest first) and the leaderboard over all
-- of them (right answers, then less time). Others see only that it exists.
DECLARE v_uid uuid := auth.uid(); v_g public.share_group_table; v_mine boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  SELECT * INTO v_g FROM public.share_group_table WHERE share_group_id = p_group_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Group.not_found'); END IF;
  v_mine := v_g.share_group_owner = v_uid;
  IF NOT v_mine AND NOT EXISTS (SELECT 1 FROM public.share_group_member_table WHERE share_group_id = p_group_id AND users_id = v_uid) THEN
    RETURN jsonb_build_object('status', 'Group.not_member', 'name', v_g.share_group_name);
  END IF;
  RETURN jsonb_build_object(
    'status', 'Group.ok', 'group_id', v_g.share_group_id, 'name', v_g.share_group_name, 'mine', v_mine,
    'code', CASE WHEN v_mine THEN v_g.share_group_code END, 'closed', v_g.share_group_closed_at IS NOT NULL,
    'host', public.get_user_fields(v_g.share_group_owner, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
    'members', (SELECT count(*) FROM public.share_group_member_table WHERE share_group_id = p_group_id),
    'quizzes', COALESCE((SELECT jsonb_agg(jsonb_build_object('quiz_id', q.share_quiz_id, 'code', q.share_quiz_code, 'title', q.share_quiz_title,
                    'status', q.share_quiz_status, 'plays', q.share_quiz_plays, 'created_at', q.share_quiz_created_at,
                    'played', EXISTS (SELECT 1 FROM public.share_attempt_table a WHERE a.share_quiz_id = q.share_quiz_id AND a.share_attempt_player = v_uid AND a.share_attempt_done IS NOT NULL))
                  ORDER BY q.share_quiz_created_at DESC)
                FROM public.share_quiz_table q WHERE q.share_group_id = p_group_id AND q.share_quiz_status <> 'hidden'), '[]'::jsonb),
    'leaderboard', COALESCE((SELECT jsonb_agg(jsonb_build_object('rank', r.rnk, 'name', r.name, 'right', r.right_n, 'ms', r.ms, 'played', r.played, 'you', r.player = v_uid) ORDER BY r.rnk)
                FROM (SELECT a.share_attempt_player AS player, max(a.share_attempt_name) AS name, sum(a.share_attempt_correct)::int AS right_n,
                             sum(a.share_attempt_ms)::bigint AS ms, count(*)::int AS played,
                             rank() OVER (ORDER BY sum(a.share_attempt_correct) DESC, sum(a.share_attempt_ms) ASC) AS rnk
                      FROM public.share_attempt_table a JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
                      WHERE q.share_group_id = p_group_id AND a.share_attempt_done IS NOT NULL
                      GROUP BY a.share_attempt_player) r
                WHERE r.rnk <= 50 OR r.player = v_uid), '[]'::jsonb));
END;
$function$;
