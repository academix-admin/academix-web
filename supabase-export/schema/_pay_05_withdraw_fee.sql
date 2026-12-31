-- _pay_05_withdraw_fee: the withdrawal fee is really taken (found 27 Dec 2026 while redoing the payment page).
--   1. A withdrawal of 1,000 coins with a 14 coin fee was checked against, shown and mailed as 1,014, but only 1,000 left the balance:
--      update_user_balance took the amount without the fee. It now takes both, and gives both back when the withdrawal fails.
--   2. write_wallet_ledger_entry took the fee off an amount that never held it, so the books showed that much less paid out.
--   3. fetch_user_transaction_by_id joined the receiver's bank details on the sender's: a withdrawal opened from a notice had no account.
--   4. The hourly money check (_money_found) expects the fee to leave from this moment on, or every new withdrawal would raise it.
-- It refuses to run while a withdrawal is on its way or waits for the books, so no payment gets half of each rule.
BEGIN;
LOCK TABLE public.transaction_table IN SHARE ROW EXCLUSIVE MODE;
DO $m$
DECLARE
  c record; d text;
  w text := E'WHEN \'TransactionType.withdraw\' THEN CASE WHEN t.transaction_receiver_status = \'TransactionStatus.failed\' THEN 0 ELSE -abs(t.transaction_sender_amount)';
  n text := E'WHEN \'TransactionType.withdraw\' THEN CASE WHEN t.transaction_receiver_status = \'TransactionStatus.failed\' THEN 0 ELSE -abs(t.transaction_sender_amount) - CASE WHEN t.transaction_created_at::timestamptz >= %L THEN t.transaction_fee ELSE 0 END';
BEGIN
  IF EXISTS (SELECT 1 FROM transaction_table WHERE transaction_type = 'TransactionType.withdraw'
             AND NOT (transaction_ledger_status IS NULL AND transaction_created_at::timestamptz < '2026-03-01')  -- from before the books (March 2026): settled long ago
             AND (transaction_receiver_status = 'TransactionStatus.pending' OR (transaction_receiver_status = 'TransactionStatus.success' AND transaction_ledger_status IS DISTINCT FROM 'written'))) THEN
    RAISE EXCEPTION '_pay_05: a withdrawal is still on its way or not in the books yet; run it when none is';
  END IF;
  FOR c IN SELECT * FROM (VALUES
    ('public.update_user_balance()',
     E'WHEN type IN (\'TransactionType.withdraw\', \'TransactionType.quiz\') THEN\n            CASE WHEN event = \'DELETE\' THEN OLD.transaction_sender_amount\n                 ELSE COALESCE(NEW.transaction_sender_amount, OLD.transaction_sender_amount)\n            END',
     E'WHEN type = \'TransactionType.withdraw\' THEN  -- _pay_05: the coins sent and the fee, out and back alike\n            CASE WHEN event = \'DELETE\' THEN ABS(OLD.transaction_sender_amount) + OLD.transaction_fee\n                 ELSE ABS(NEW.transaction_sender_amount) + NEW.transaction_fee\n            END\n        WHEN type = \'TransactionType.quiz\' THEN\n            CASE WHEN event = \'DELETE\' THEN OLD.transaction_sender_amount\n                 ELSE COALESCE(NEW.transaction_sender_amount, OLD.transaction_sender_amount)\n            END'),
    ('public.write_wallet_ledger_entry(uuid)',
     'v_adc_amount  := ABS(v_sender_amount) - v_t_fee;',
     'v_adc_amount  := ABS(v_sender_amount);  -- _pay_05: the fee is not inside it; row 4 books it'),
    ('public.fetch_user_transaction_by_id(uuid,text,text,text,text,uuid)',
     'payment_details_table rpdt ON spdt.payment_details_id = rppt.payment_details_id',
     'payment_details_table rpdt ON rpdt.payment_details_id = rppt.payment_details_id')
  ) v(fn, was, now) LOOP
    d := replace(pg_get_functiondef(c.fn::regprocedure), chr(13), '');
    IF (length(d) - length(replace(d, c.was, ''))) <> length(c.was) THEN RAISE EXCEPTION '_pay_05: % is not as expected', c.fn; END IF;
    EXECUTE replace(d, c.was, c.now);
  END LOOP;
  d := replace(pg_get_functiondef('public._money_found()'::regprocedure), chr(13), '');
  IF length(d) - length(replace(d, w, '')) <> length(w) OR d ~ '>= ''[^'']+'' THEN t\.transaction_fee' THEN RAISE EXCEPTION '_pay_05: the money check is not as expected'; END IF;
  EXECUTE replace(d, w, format(n, now()));
END $m$;
COMMIT;
