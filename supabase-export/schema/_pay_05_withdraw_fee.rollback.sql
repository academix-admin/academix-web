BEGIN;
LOCK TABLE public.transaction_table IN SHARE ROW EXCLUSIVE MODE;
DO $m$
DECLARE
  c record; d text;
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
    IF (length(d) - length(replace(d, c.now, ''))) <> length(c.now) THEN RAISE EXCEPTION '_pay_05: % is not as expected', c.fn; END IF;
    EXECUTE replace(d, c.now, c.was);
  END LOOP;
  -- Withdrawals made while it was live did take the fee: the money check keeps that stretch of time, and closes it here.
  d := replace(pg_get_functiondef('public._money_found()'::regprocedure), chr(13), '');
  IF d !~ 'CASE WHEN t\.transaction_created_at::timestamptz >= ''[^'']+'' THEN t\.transaction_fee ELSE 0 END' THEN RAISE EXCEPTION '_pay_05: the money check is not as expected'; END IF;
  EXECUTE regexp_replace(d, '(t\.transaction_created_at::timestamptz >= ''[^'']+'') THEN t\.transaction_fee ELSE 0 END', format('\1 AND t.transaction_created_at::timestamptz < %L THEN t.transaction_fee ELSE 0 END', now()));
END $m$;
COMMIT;
