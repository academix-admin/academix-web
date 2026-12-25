-- schema:   public
-- function: integrity_holds(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.integrity_holds(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN
    RETURN jsonb_build_object('status', 'Hold.not_allowed');
  END IF;
  RETURN jsonb_build_object('status', 'Hold.list', 'holds', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'prize_hold_id', h.prize_hold_id, 'pools_id', h.pools_id, 'amount', h.amount, 'score', h.score, 'evidence', h.evidence,
      'void_votes', cardinality(h.void_votes), 'you_voted', auth.uid() = ANY (h.void_votes),
      'created_at', h.created_at, 'release_at', h.created_at + INTERVAL '72 hours',
      'topic', (SELECT translation FROM translate(t.topics_identity, p_locale)),
      'player', get_user_fields(h.users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])
    ) ORDER BY h.created_at)
    FROM prize_hold_table h
    JOIN pools_table p ON p.pools_id = h.pools_id
    LEFT JOIN topics_table t ON t.topics_id = p.topics_id
    WHERE h.hold_status = 'held'), '[]'::jsonb),
    -- _quiz_05: accounts that keep meeting in 1v1 with lopsided results (the nightly scan, last 14 days).
    'pairings', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'games', pf.games, 'a_wins', pf.a_wins, 'b_wins', pf.b_wins, 'found_on', pf.window_end,
        'a', get_user_fields(pf.user_a, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
        'b', get_user_fields(pf.user_b, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])
      ) ORDER BY pf.window_end DESC, pf.games DESC)
      FROM pairing_flag_table pf WHERE pf.window_end > CURRENT_DATE - 14), '[]'::jsonb));
END;
$function$

