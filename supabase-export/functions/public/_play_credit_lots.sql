-- schema:   public
-- function: _play_credit_lots(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._play_credit_lots(p_user uuid)
 RETURNS TABLE(code_id uuid, description text, source text, amount numeric, remaining numeric, expires timestamp with time zone, created_at text, live boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _wallet_01: every credit issued to the player (not entry codes, not codes with winning rules, not
  -- codes used whole the old way), what is left of it after the entries it is paying, and its expiry
  -- (24 hours after a return when it expired while an entry held it).
  SELECT c.redeem_code_id, c.redeem_code_description, c.redeem_code_source, c.redeem_code_amount::numeric,
         GREATEST(c.redeem_code_amount - COALESCE(held.amount, 0), 0)::numeric,
         CASE WHEN c.redeem_code_expires IS NULL THEN NULL
              ELSE GREATEST(c.redeem_code_expires, COALESCE(back.at + interval '24 hours', c.redeem_code_expires)) END,
         c.redeem_code_created_at,
         c.redeem_code_active
           AND GREATEST(c.redeem_code_amount - COALESCE(held.amount, 0), 0) > 0
           AND (c.redeem_code_expires IS NULL
                OR GREATEST(c.redeem_code_expires, COALESCE(back.at + interval '24 hours', c.redeem_code_expires)) > now())
  FROM redeem_code_table c
  LEFT JOIN LATERAL (
    SELECT sum(h.amount) AS amount FROM play_credit_hold_table h
    WHERE h.source_code_id = c.redeem_code_id AND h.returned_at IS NULL
      AND EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = h.entry_code_id)
  ) held ON true
  LEFT JOIN LATERAL (
    SELECT max(h.returned_at) AS at FROM play_credit_hold_table h
    WHERE h.source_code_id = c.redeem_code_id AND h.returned_at >= c.redeem_code_expires AND h.created_at < c.redeem_code_expires
  ) back ON true
  WHERE c.users_id = p_user
    AND c.redeem_code_source IS DISTINCT FROM 'ENTRY'
    AND c.redeem_code_rule_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = c.redeem_code_id)
$function$

