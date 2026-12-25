-- schema:   public
-- function: first_game_report()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.first_game_report()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT _is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'First.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'First.ok', 'given', (SELECT count(*) FROM first_game_table), 'pot', (SELECT balance FROM credit_pot_table WHERE pot = 'promo'),
    'groups', (SELECT coalesce(jsonb_object_agg(kind, j), '{}') FROM (
      SELECT f.kind, jsonb_build_object('people', count(*), 'played', count(*) FILTER (WHERE x.games > 0), 'paid_themselves', count(*) FILTER (WHERE x.own > 0),
               'paid_percent', round(100.0 * count(*) FILTER (WHERE x.own > 0) / nullif(count(*) FILTER (WHERE x.games > 0), 0))) AS j
        FROM first_game_table f CROSS JOIN LATERAL (
          SELECT count(*) AS games, count(*) FILTER (WHERE m.transaction_id IS NOT NULL AND (f.kind = 'free' OR m.redeemable_id IS NULL)) AS own
            FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id AND p.pools_paid_at IS NOT NULL WHERE m.users_id = f.users_id) x
       WHERE f.claimed_at < now() - interval '14 days' GROUP BY f.kind) g));
END $function$

