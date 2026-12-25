-- _launch_05_tonight_link: "Join me at 8pm", a link anyone can open (ACADEMIX_PLAN Part X, row 7).
-- Signed out: tonight's topic, time, entry and how many are in, and the first name and picture of who sent it.
BEGIN;
CREATE OR REPLACE FUNCTION public.tonight_public(p_locale text DEFAULT 'en', p_ref text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE g jsonb := get_scheduled_game(p_locale); v_from jsonb;
BEGIN
  IF p_ref IS NOT NULL AND length(p_ref) BETWEEN 2 AND 40 THEN
    SELECT jsonb_build_object('username', users_username, 'name', split_part(btrim(users_names), ' ', 1), 'image', users_image) INTO v_from
      FROM users_table WHERE users_username = p_ref;
  END IF;
  RETURN jsonb_build_object('status', g->>'status', 'topic', g->'topic', 'starts_at', g->'starts_at', 'price', g->'price', 'questions', g->'questions',
    'min_players', g->'min_players', 'players', g->'players', 'started', g->'started', 'from', v_from);
END $f$;
REVOKE ALL ON FUNCTION public.tonight_public(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.tonight_public(text, text) TO anon, authenticated, service_role;
COMMIT;
