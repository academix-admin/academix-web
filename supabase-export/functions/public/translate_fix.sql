-- schema:   public
-- function: translate_fix(p_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_fix(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_me uuid := public._translator(); v public.content_translation_table;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  SELECT * INTO v FROM public.content_translation_table WHERE translation_id = p_id AND users_id = v_me AND state IN ('refused', 'taken') FOR UPDATE;
  IF NOT FOUND OR NOT public._translation_open(v.kind, v.content_id, v.from_code, v.into_code) THEN RETURN jsonb_build_object('status', 'Translate.gone'); END IF;
  BEGIN
    UPDATE public.content_translation_table SET state = 'taken', taken_at = now() WHERE translation_id = p_id;
  EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Translate.gone');
  END;
  RETURN jsonb_build_object('status', 'Translate.next', 'item', public._translation_card(p_id));
END $function$

