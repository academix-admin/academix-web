-- Sessions are made as the sign-in service makes them: its own database user, no web request around it.
CREATE TRIGGER t_gate BEFORE INSERT ON auth.sessions FOR EACH ROW EXECUTE FUNCTION public.gate_new_session();
DELETE FROM public.ip_geo_cache;
DELETE FROM public.features_table WHERE features_checker = 'Features.sign_in';
INSERT INTO public.features_table (features_active, features_checker, features_identity, country_control, language_control, age_control, gender_control)
VALUES (true, 'Features.sign_in', '{"en": "Sign in"}', '{"en": {"ng": {"value": true}, "rw": {"value": true}, "fr": {"value": false}}}',
  '{"en": {"en": {"value": true}}}', '{"en": {}}', '{"en": {"m": {"value": true}, "f": {"value": true}}}');
GRANT USAGE ON SCHEMA auth, public TO supabase_auth_admin; GRANT INSERT, SELECT ON auth.sessions TO supabase_auth_admin;
CREATE FUNCTION pg_temp.try(p_ip inet) RETURNS text LANGUAGE plpgsql AS $$
BEGIN INSERT INTO auth.sessions (id, user_id, ip) VALUES (gen_random_uuid(), gen_random_uuid(), p_ip); RETURN 'in';
EXCEPTION WHEN raise_exception THEN RETURN SQLERRM; END $$;
DO $t$ DECLARE v text;
BEGIN
  SET SESSION AUTHORIZATION supabase_auth_admin; v := pg_temp.try('196.12.0.9'); SET SESSION AUTHORIZATION postgres;
  IF v <> 'in' THEN RAISE EXCEPTION 'TEST a first visit from a new address was refused: %', v; END IF;
  SET SESSION AUTHORIZATION supabase_auth_admin; v := pg_temp.try('2c0f:eb68::1'); SET SESSION AUTHORIZATION postgres;
  IF v <> 'in' THEN RAISE EXCEPTION 'TEST a first visit from an IPv6 address was refused: %', v; END IF;
  IF (SELECT status FROM public.ip_geo_cache WHERE ip = '196.12.0.9') IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'TEST the address is not being looked up'; END IF;

  -- Once the lookup answers: Rwanda goes on, a country that is off is refused, a blocked address is refused.
  UPDATE public.ip_geo_cache SET status = 'ok', country_code = 'rw', resolved_at = now(), request_id = NULL;
  INSERT INTO public.ip_geo_cache (ip, status, country_code, resolved_at) VALUES ('5.5.5.5', 'ok', 'fr', now());
  INSERT INTO public.geo_blocklist (block_type, cidr_range, active) VALUES ('ip', '7.7.7.0/24', true);
  SET SESSION AUTHORIZATION supabase_auth_admin; v := pg_temp.try('196.12.0.9'); SET SESSION AUTHORIZATION postgres;
  IF v <> 'in' THEN RAISE EXCEPTION 'TEST Rwanda was refused: %', v; END IF;
  SET SESSION AUTHORIZATION supabase_auth_admin; v := pg_temp.try('5.5.5.5'); SET SESSION AUTHORIZATION postgres;
  IF v <> 'AX_SIGNIN_GATE:Feature.unavailable' THEN RAISE EXCEPTION 'TEST a country that is off got in: %', v; END IF;
  SET SESSION AUTHORIZATION supabase_auth_admin; v := pg_temp.try('7.7.7.7'); SET SESSION AUTHORIZATION postgres;
  IF v <> 'AX_SIGNIN_GATE:Region.blocked' THEN RAISE EXCEPTION 'TEST a blocked address got in: %', v; END IF;

  -- Sign-in switched off for everybody stays off, known country or not.
  UPDATE public.features_table SET features_active = false WHERE features_checker = 'Features.sign_in';
  SET SESSION AUTHORIZATION supabase_auth_admin; v := pg_temp.try('8.8.4.4'); SET SESSION AUTHORIZATION postgres;
  IF v <> 'AX_SIGNIN_GATE:Feature.unavailable' THEN RAISE EXCEPTION 'TEST sign-in is off but somebody got in: %', v; END IF;
END $t$;
