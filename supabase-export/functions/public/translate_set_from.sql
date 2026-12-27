-- schema:   public
-- function: translate_set_from(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_set_from(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_me uuid := public._translator(); v_code text := lower(btrim(coalesce(p_code, '')));
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  IF v_code = public._my_language(v_me) OR NOT EXISTS (SELECT 1 FROM public.language_table WHERE lower(language_code) = v_code AND language_visible) THEN RETURN jsonb_build_object('status', 'Translate.bad_language'); END IF;
  INSERT INTO public.content_translator_table (users_id, from_code) VALUES (v_me, v_code) ON CONFLICT (users_id) DO UPDATE SET from_code = excluded.from_code, updated_at = now();
  UPDATE public.content_translation_table SET state = 'left' WHERE users_id = v_me AND state = 'taken' AND from_code <> v_code;
  RETURN jsonb_build_object('status', 'Translate.saved', 'from', v_code);
END $function$

