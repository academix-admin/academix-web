-- Reads only, counts and sums only, nobody named: has anyone used the hole _pay_07 closes? All of `crossed` and `made_up` and `not_numbers` should be 0.
-- `prizes_no_game` holds honest ones too (an invite's cash, a gift's change, an advert's money back): look closer only if it is more than those explain.
WITH t AS (
  SELECT x.*, s.users_id AS from_user, r.users_id AS to_user, x.transaction_created_at::timestamptz AS at
    FROM transaction_table x LEFT JOIN payment_profile_table s ON s.payment_profile_id = x.payment_profile_sender_id LEFT JOIN payment_profile_table r ON r.payment_profile_id = x.payment_profile_receiver_id)
SELECT count(*) FILTER (WHERE transaction_type IN ('TransactionType.withdraw', 'TransactionType.top_up') AND from_user IS DISTINCT FROM to_user) AS crossed,
       count(*) FILTER (WHERE transaction_type = 'TransactionType.participation' AND from_user IS NOT NULL) AS made_up,
       count(*) FILTER (WHERE transaction_sender_amount IN ('NaN', 'Infinity', '-Infinity') OR transaction_receiver_amount IN ('NaN', 'Infinity', '-Infinity')) + (SELECT count(*) FROM personal.users_balance_table WHERE users_balance_amount IN ('NaN', 'Infinity')) AS not_numbers,
       count(*) FILTER (WHERE transaction_type = 'TransactionType.participation' AND pools_id IS NULL) AS prizes_no_game,
       coalesce(sum(transaction_receiver_amount) FILTER (WHERE transaction_type = 'TransactionType.participation' AND pools_id IS NULL), 0) AS prizes_no_game_coins,
       max(at) FILTER (WHERE transaction_type = 'TransactionType.participation' AND pools_id IS NULL) AS prizes_no_game_last,
       count(*) FILTER (WHERE transaction_type = 'TransactionType.withdraw' AND at > '2026-12-24') AS withdrawals_since_24_dec
  FROM t;
