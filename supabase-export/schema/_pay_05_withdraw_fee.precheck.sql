-- Everything _pay_05 needs: no withdrawal on its way, and the three functions as they were read on 27 Dec 2026.
SELECT NOT EXISTS (SELECT 1 FROM transaction_table WHERE transaction_type = 'TransactionType.withdraw' AND NOT (transaction_ledger_status IS NULL AND transaction_created_at::timestamptz < '2026-03-01')
         AND (transaction_receiver_status = 'TransactionStatus.pending' OR (transaction_receiver_status = 'TransactionStatus.success' AND transaction_ledger_status IS DISTINCT FROM 'written'))) AS none_waiting,
       position('WHEN type IN (''TransactionType.withdraw'', ''TransactionType.quiz'') THEN' || chr(10) || '            CASE' IN replace(pg_get_functiondef('public.update_user_balance()'::regprocedure), chr(13), '')) > 0 AS balance_ready,
       position('ABS(v_sender_amount) - v_t_fee;' IN pg_get_functiondef('public.write_wallet_ledger_entry(uuid)'::regprocedure)) > 0 AS ledger_ready,
       position('rpdt ON spdt.payment_details_id' IN pg_get_functiondef('public.fetch_user_transaction_by_id(uuid,text,text,text,text,uuid)'::regprocedure)) > 0 AS read_ready,
       position('THEN 0 ELSE -abs(t.transaction_sender_amount) END' IN pg_get_functiondef('public._money_found()'::regprocedure)) > 0 AS check_ready;
