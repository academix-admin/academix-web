-- schema:   public
-- function: translate_save(p_id uuid, p_words jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_save(p_id uuid, p_words jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_me uuid := public._translator(); v public.content_translation_table; s jsonb; v_text text; v_why text; o jsonb; v_opt text; v_options jsonb := '{}'::jsonb;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  SELECT * INTO v FROM public.content_translation_table WHERE translation_id = p_id AND users_id = v_me FOR UPDATE;
  IF NOT FOUND OR v.state NOT IN ('taken', 'left') OR NOT public._translation_open(v.kind, v.content_id, v.from_code, v.into_code) THEN RETURN jsonb_build_object('status', 'Translate.gone'); END IF;
  s := public._translation_source(v.kind, v.content_id, v.from_code);
  v_text := btrim(regexp_replace(coalesce(p_words ->> 'text', ''), '\s+', ' ', 'g')); v_why := btrim(regexp_replace(coalesce(p_words ->> 'why', ''), '\s+', ' ', 'g'));
  IF length(v_text) < 1 OR length(v_text) > (CASE WHEN v.kind = 'question' THEN 240 ELSE 80 END) THEN RETURN jsonb_build_object('status', 'Translate.missing', 'part', 'text'); END IF;
  -- A name can be the same in two languages; a question cannot.
  IF v.kind = 'question' AND lower(v_text) = lower(btrim(s ->> 'text')) THEN RETURN jsonb_build_object('status', 'Translate.same'); END IF;
  FOR o IN SELECT * FROM jsonb_array_elements(s -> 'options') LOOP
    v_opt := btrim(regexp_replace(coalesce(p_words -> 'options' ->> (o ->> 'id'), ''), '\s+', ' ', 'g'));
    IF length(v_opt) < 1 OR length(v_opt) > 100 THEN RETURN jsonb_build_object('status', 'Translate.missing', 'part', 'options'); END IF;
    IF EXISTS (SELECT 1 FROM jsonb_each_text(v_options) e WHERE lower(e.value) = lower(v_opt)) THEN RETURN jsonb_build_object('status', 'Translate.twice'); END IF;
    v_options := v_options || jsonb_build_object(o ->> 'id', v_opt);
  END LOOP;
  IF s ->> 'why' IS NOT NULL AND (length(v_why) < 10 OR length(v_why) > 360) THEN RETURN jsonb_build_object('status', 'Translate.missing', 'part', 'why'); END IF;
  BEGIN
    UPDATE public.content_translation_table SET state = 'waiting', sent_at = now(), reason = NULL, checked_by = NULL, checked_at = NULL,
           words = jsonb_build_object('text', v_text, 'options', v_options) || CASE WHEN s ->> 'why' IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('why', v_why) END
     WHERE translation_id = p_id;
  EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Translate.gone');   -- left too long, and someone else has it
  END;
  RETURN jsonb_build_object('status', 'Translate.sent');
END $function$

