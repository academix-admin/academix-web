-- Expect: ready true (the live function is the one this was written from), one true.
SELECT position('IF r_user_id <> p_user_id AND s_user_id <> p_user_id THEN' IN d) > 0 AND position('IF p_amount <= 0 THEN' IN d) > 0 AND position('_pay_07' IN d) = 0 AS ready,
       (SELECT count(*) = 1 FROM pg_proc WHERE proname = 'handle_user_payment') AS one
  FROM (SELECT pg_get_functiondef(oid) AS d FROM pg_proc WHERE proname = 'handle_user_payment') f;
