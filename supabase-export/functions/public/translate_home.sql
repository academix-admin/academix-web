-- schema:   public
-- function: translate_home(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_home(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_me uuid := public._translator(); v_into text; v_from text; v_proven boolean; v_waiting int; v_today int; v_limit int;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  v_into := public._my_language(v_me);
  SELECT from_code INTO v_from FROM content_translator_table WHERE users_id = v_me;
  IF v_from = v_into THEN v_from := NULL; END IF;
  v_proven := public._translator_proven(v_me);
  SELECT count(*) FILTER (WHERE state = 'waiting'), count(*) FILTER (WHERE taken_at > now() - interval '1 day') INTO v_waiting, v_today FROM content_translation_table WHERE users_id = v_me;
  v_limit := public._translate_cfg('translate_daily', 60);
  RETURN jsonb_build_object('status', 'Translate.ok', 'writer_share', LEAST(public._translate_cfg('translate_writer_share', 20), 100), 'from', v_from, 'into', v_into, 'proven', v_proven, 'prove', public._translate_cfg('translate_prove', 5),
    'approved', (SELECT count(*) FROM content_translation_table WHERE users_id = v_me AND state = 'approved'), 'waiting', v_waiting, 'left_today', GREATEST(v_limit - v_today, 0),
    'back', (SELECT coalesce(jsonb_agg(jsonb_build_object('translation_id', b.translation_id, 'kind', b.kind, 'reason', b.reason, 'text', public._translation_source(b.kind, b.content_id, b.from_code) ->> 'text') ORDER BY b.checked_at DESC), '[]'::jsonb)
               FROM (SELECT * FROM content_translation_table t WHERE t.users_id = v_me AND t.state = 'refused' AND t.into_code = v_into AND public._translation_open(t.kind, t.content_id, t.from_code, t.into_code)
                       AND NOT EXISTS (SELECT 1 FROM content_translation_table o WHERE o.kind = t.kind AND o.content_id = t.content_id AND o.into_code = t.into_code AND o.state IN ('taken', 'waiting', 'approved'))
                     ORDER BY t.checked_at DESC LIMIT 20) b),
    'languages', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', lower(l.language_code), 'name', (SELECT translation FROM translate(l.language_identity, p_locale))) ORDER BY l.language_code), '[]'::jsonb)
                    FROM language_table l WHERE l.language_visible));
END $function$

