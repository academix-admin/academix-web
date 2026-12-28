-- schema:   public
-- function: what_is_open(p_country text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.what_is_open(p_country text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := CASE WHEN is_guest() THEN NULL ELSE auth.uid() END; v_country text;
BEGIN
  v_country := lower(coalesce(nullif(left(p_country, 2), ''), nullif(nullif(current_setting('request.headers', true), '')::jsonb ->> 'cf-ipcountry', 'XX'),
    (SELECT c.country_two_iso_code FROM users_table u JOIN country_table c USING (country_id) WHERE u.users_id = v_me)));
  RETURN jsonb_build_object('games', _open_here('Features.quiz_taking', v_me, v_country), 'add', _open_here('Features.top_up', v_me, v_country), 'out', _open_here('Features.withdraw', v_me, v_country),
    'tell', v_me IS NOT NULL AND _share_is_adult(v_me), 'told', EXISTS (SELECT 1 FROM open_wait_table WHERE users_id = v_me AND told_at IS NULL));
END $function$

