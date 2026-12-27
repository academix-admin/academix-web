-- schema:   public
-- function: translate_check_next(p_skip uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_check_next(p_skip uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_me uuid := public._translation_checker(); v_into text; v_id uuid; v_n int;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_checker'); END IF;
  v_into := public._my_language(v_me);
  SELECT count(*) INTO v_n FROM public.content_translation_table WHERE state = 'waiting' AND into_code = v_into AND users_id <> v_me;
  -- Oldest first; from a few, so two checkers rarely open the same one. Skipped now, it comes round again later.
  SELECT x.translation_id INTO v_id FROM (SELECT translation_id FROM public.content_translation_table WHERE state = 'waiting' AND into_code = v_into AND users_id <> v_me AND translation_id IS DISTINCT FROM p_skip ORDER BY sent_at LIMIT 10) x ORDER BY random() LIMIT 1;
  IF v_id IS NULL THEN RETURN jsonb_build_object('status', 'Translate.none', 'waiting', v_n); END IF;
  UPDATE public.content_translation_table SET shown_to = shown_to || v_me WHERE translation_id = v_id AND NOT v_me = ANY (shown_to);
  RETURN jsonb_build_object('status', 'Translate.next', 'waiting', v_n, 'item', public._translation_card(v_id));
END $function$

