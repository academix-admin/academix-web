DO $t$
DECLARE r jsonb; t uuid; n int := 0;
BEGIN
  PERFORM set_config('request.headers', '{"cf-connecting-ip":"41.1.1.1"}', true);
  r := public.sign_up_ticket(); t := (r ->> 'ticket')::uuid;
  ASSERT r ->> 'status' = 'SignUp.ticket' AND t IS NOT NULL, r::text;
  ASSERT public.sign_up_take(t), 'a new ticket works'; ASSERT NOT public.sign_up_take(t), 'once';
  ASSERT NOT public.sign_up_take(gen_random_uuid()) AND NOT public.sign_up_take(NULL), 'a made-up one does not';
  t := (public.sign_up_ticket() ->> 'ticket')::uuid; UPDATE public.sign_up_ticket_table SET made_at = now() - interval '31 minutes' WHERE ticket = t;
  ASSERT NOT public.sign_up_take(t), 'an old one does not';
  ASSERT NOT EXISTS (SELECT 1 FROM public.sign_up_ticket_table WHERE place LIKE '%41.1%'), 'the address is not kept';

  -- 300 an hour from one place, and another place is not held up.
  FOR i IN 1..310 LOOP IF public.sign_up_ticket() ->> 'status' = 'SignUp.ticket' THEN n := n + 1; END IF; END LOOP;
  ASSERT n = 298, 'the 300th is the last: ' || n;
  PERFORM set_config('request.headers', '{"cf-connecting-ip":"41.1.1.2"}', true);
  ASSERT public.sign_up_ticket() ->> 'status' = 'SignUp.ticket', 'the next house';
  UPDATE public.sign_up_ticket_table SET made_at = now() - interval '61 minutes'; PERFORM set_config('request.headers', '{"cf-connecting-ip":"41.1.1.1"}', true);
  ASSERT public.sign_up_ticket() ->> 'status' = 'SignUp.ticket', 'an hour later';

  ASSERT public.sign_up_may_tell('Ada@x.co') AND public.sign_up_may_tell('ada@x.co ') AND public.sign_up_may_tell('ada@x.co') AND NOT public.sign_up_may_tell('ada@x.co'), 'three emails a day';
  ASSERT public.sign_up_may_tell('obi@x.co'), 'another member';
  UPDATE public.sign_in_try_table SET at = now() - interval '25 hours'; ASSERT public.sign_up_may_tell('ada@x.co'), 'the next day';

  ASSERT public.guest_allowed_path('/rpc/sign_up_ticket') AND public.guest_allowed_path('/rpc/sign_in_contact') AND NOT public.guest_allowed_path('/rpc/sign_up_take'), 'guests';
  ASSERT has_function_privilege('anon', 'public.sign_up_ticket()', 'EXECUTE') AND NOT has_function_privilege('anon', 'public.sign_up_take(uuid)', 'EXECUTE')
     AND NOT has_function_privilege('authenticated', 'public.sign_up_may_tell(text)', 'EXECUTE') AND NOT has_table_privilege('anon', 'public.sign_up_ticket_table', 'SELECT'), 'who may ask';
END $t$;
