DO $t$
DECLARE g uuid := gen_random_uuid(); n int;
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.pools_table (pools_id, topics_id, challenge_id, pools_code, sort_created_id, sort_updated_id) VALUES (g, gen_random_uuid(), gen_random_uuid(), 'LOCK04', 'a', 'a');
  SET LOCAL session_replication_role = origin;
  GRANT USAGE ON SCHEMA public TO anon, authenticated; GRANT SELECT ON public.pools_table TO anon, authenticated;

  PERFORM set_config('request.path', '/pools_table', true);
  SET LOCAL ROLE anon; SELECT count(*) INTO n FROM public.pools_table WHERE pools_id = g; RESET ROLE; ASSERT n = 0, 'a visitor reads no game';
  SET LOCAL ROLE authenticated; SELECT count(*) INTO n FROM public.pools_table WHERE pools_id = g; RESET ROLE; ASSERT n = 1, 'a signed-in screen still does';
  PERFORM set_config('request.path', '/rpc/tonight', true);
  SET LOCAL ROLE anon; SELECT count(*) INTO n FROM public.pools_table WHERE pools_id = g; RESET ROLE; ASSERT n = 1, 'our functions still do';
END $t$;
