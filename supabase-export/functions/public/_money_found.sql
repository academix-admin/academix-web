-- schema:   public
-- function: _money_found()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._money_found()
 RETURNS TABLE(kind text, ref text, measure numeric, facts jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH pay AS (
    SELECT t.*, t.transaction_created_at::timestamptz AS made, p.users_id,
      -- The same rules as update_user_balance, read from where each payment stands now.
      CASE t.transaction_type
        WHEN 'TransactionType.top_up' THEN CASE WHEN t.transaction_sender_status = 'TransactionStatus.success' THEN abs(t.transaction_receiver_amount) ELSE 0 END
        WHEN 'TransactionType.withdraw' THEN CASE WHEN t.transaction_receiver_status = 'TransactionStatus.failed' THEN 0 ELSE -abs(t.transaction_sender_amount) - CASE WHEN t.transaction_created_at::timestamptz >= '2026-12-31 06:41:28.394937+00' THEN t.transaction_fee ELSE 0 END END
        WHEN 'TransactionType.quiz' THEN CASE WHEN t.transaction_receiver_status = 'TransactionStatus.failed' THEN 0 ELSE -abs(t.transaction_sender_amount) END
        WHEN 'TransactionType.participation' THEN CASE WHEN t.transaction_receiver_status = 'TransactionStatus.success' THEN abs(t.transaction_receiver_amount) ELSE 0 END
        ELSE 0 END AS moves
    FROM transaction_table t
    JOIN payment_profile_table p ON p.payment_profile_id = CASE WHEN t.transaction_type = 'TransactionType.participation' THEN t.payment_profile_receiver_id ELSE t.payment_profile_sender_id END),
  owed AS (SELECT users_id, sum(moves) AS total FROM pay GROUP BY users_id),
  took AS (SELECT pools_id, max(transaction_updated_at) AS last FROM pay WHERE transaction_type = 'TransactionType.quiz' AND transaction_receiver_status = 'TransactionStatus.success' AND transaction_sender_amount <> 0 AND pools_id IS NOT NULL GROUP BY pools_id)
  SELECT 'balance', users_id::text, round(coalesce(b.users_balance_amount, 0) - coalesce(o.total, 0), 2),
         jsonb_build_object('who', u.users_username, 'has', round(coalesce(b.users_balance_amount, 0), 2), 'should', round(coalesce(o.total, 0), 2))
    FROM personal.users_balance_table b FULL JOIN owed o USING (users_id) LEFT JOIN users_table u USING (users_id)
   WHERE users_id IS NOT NULL AND abs(coalesce(b.users_balance_amount, 0) - coalesce(o.total, 0)) >= 0.01
  UNION ALL
  SELECT 'payment', transaction_id::text, 0, jsonb_build_object('amount', transaction_receiver_amount, 'at', made) FROM pay
   WHERE transaction_type IN ('TransactionType.top_up', 'TransactionType.buy_in') AND transaction_sender_status = 'TransactionStatus.pending' AND made < now() - interval '24 hours'
  UNION ALL
  SELECT 'withdraw', transaction_id::text, 0, jsonb_build_object('amount', transaction_sender_amount, 'at', made) FROM pay
   WHERE transaction_type = 'TransactionType.withdraw' AND transaction_receiver_status = 'TransactionStatus.pending' AND made < now() - interval '6 hours'
  UNION ALL
  SELECT 'books', transaction_id::text, 0, jsonb_build_object('amount', transaction_receiver_amount, 'at', made) FROM pay
   WHERE transaction_type IN ('TransactionType.top_up', 'TransactionType.withdraw') AND transaction_ledger_status IN ('pending', 'failed') AND transaction_updated_at < now() - interval '2 hours'
     AND (transaction_type = 'TransactionType.top_up' AND transaction_sender_status = 'TransactionStatus.success' OR transaction_type = 'TransactionType.withdraw' AND transaction_receiver_status = 'TransactionStatus.success')
  UNION ALL
  -- An entry held: neither taken, as when a game starts, nor given back, as when it does not.
  SELECT 'entry', y.transaction_id::text, 0, jsonb_build_object('amount', y.transaction_sender_amount, 'at', y.made) FROM pay y LEFT JOIN pools_table g ON g.pools_id = y.pools_id
   WHERE y.transaction_type = 'TransactionType.quiz' AND y.transaction_receiver_status = 'TransactionStatus.pending'
     AND (y.made < now() - interval '24 hours' OR y.made < now() - interval '1 hour' AND (g.pools_id IS NULL OR g.pools_status IN ('Pools.active', 'Pools.closed')))
  UNION ALL
  SELECT 'game', g.pools_id::text, 0, jsonb_build_object('code', g.pools_code, 'at', k.last, 'step', CASE WHEN g.pools_paid_at IS NULL THEN 'paid' WHEN g.pools_rewarded_at IS NULL THEN 'rewarded' ELSE 'finished' END)
    FROM took k JOIN pools_table g USING (pools_id) WHERE k.last < now() - interval '3 hours' AND (g.pools_paid_at IS NULL OR g.pools_rewarded_at IS NULL OR g.pools_completed_at IS NULL)
  UNION ALL
  SELECT 'backup', 'nightly', 0, jsonb_build_object('at', max(at)) FROM backup_run_table HAVING max(at) < now() - interval '30 hours' $function$

