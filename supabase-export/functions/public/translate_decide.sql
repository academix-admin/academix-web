-- schema:   public
-- function: translate_decide(p_id uuid, p_ok boolean, p_reason text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_decide(p_id uuid, p_ok boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_me uuid := public._translation_checker(); v public.content_translation_table; v_reason text := btrim(coalesce(p_reason, ''));
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_checker'); END IF;
  SELECT * INTO v FROM public.content_translation_table WHERE translation_id = p_id FOR UPDATE;
  IF NOT FOUND OR v.users_id = v_me OR v.into_code IS DISTINCT FROM public._my_language(v_me) OR NOT v_me = ANY (v.shown_to) THEN RETURN jsonb_build_object('status', 'Translate.not_yours'); END IF;
  IF v.state <> 'waiting' THEN RETURN jsonb_build_object('status', 'Translate.done'); END IF;
  IF NOT coalesce(p_ok, false) THEN
    IF length(v_reason) < 3 OR length(v_reason) > 200 THEN RETURN jsonb_build_object('status', 'Translate.reason'); END IF;
    UPDATE public.content_translation_table SET state = 'refused', reason = v_reason, checked_by = v_me, checked_at = now() WHERE translation_id = p_id;
    RETURN jsonb_build_object('status', 'Translate.refused');
  END IF;
  -- The content is locked before it is looked at, so what is approved is what is written.
  IF v.kind = 'question' THEN PERFORM 1 FROM public.questions_table WHERE questions_id = v.content_id FOR UPDATE;
  ELSIF v.kind = 'topic' THEN PERFORM 1 FROM public.topics_table WHERE topics_id = v.content_id FOR UPDATE;
  ELSE PERFORM 1 FROM public.topic_category_table WHERE topic_category_id = v.content_id FOR UPDATE; END IF;
  IF NOT public._translation_open(v.kind, v.content_id, v.from_code, v.into_code) THEN
    UPDATE public.content_translation_table SET state = 'left' WHERE translation_id = p_id;
    RETURN jsonb_build_object('status', 'Translate.gone');
  END IF;
  IF v.kind = 'question' THEN
    -- Every answer: the translated words, or (a number) as it was.
    UPDATE public.options_table o SET options_identity = o.options_identity || jsonb_build_object(v.into_code, coalesce(v.words -> 'options' ->> o.options_id::text, o.options_identity ->> v.from_code, o.options_identity ->> 'en', ''))
     WHERE o.questions_id = v.content_id;
    UPDATE public.questions_table q SET questions_identity = q.questions_identity || jsonb_build_object(v.into_code, v.words ->> 'text'),
           questions_created_by = q.questions_created_by || jsonb_build_object(v.into_code, v.users_id), questions_reviewed_by = coalesce(q.questions_reviewed_by, '{}'::jsonb) || jsonb_build_object(v.into_code, v_me),
           approval_status = q.approval_status || jsonb_build_object(v.into_code, 'Approval.approved'),
           questions_explanation = q.questions_explanation || CASE WHEN v.words ? 'why' THEN jsonb_build_object(v.into_code, v.words ->> 'why') ELSE '{}'::jsonb END,
           age_control = q.age_control || public._control_into(q.age_control, v.from_code, v.into_code), country_control = q.country_control || public._control_into(q.country_control, v.from_code, v.into_code), gender_control = q.gender_control || public._control_into(q.gender_control, v.from_code, v.into_code), language_control = q.language_control || public._control_into(q.language_control, v.from_code, v.into_code), questions_updated_at = now()
     WHERE q.questions_id = v.content_id;
  -- A topic or category keeps its maker: only its name and that language's approval are added.
  ELSIF v.kind = 'topic' THEN
    UPDATE public.topics_table SET topics_identity = topics_identity || jsonb_build_object(v.into_code, v.words ->> 'text'), approval_status = approval_status || jsonb_build_object(v.into_code, 'Approval.approved'),
           age_control = age_control || public._control_into(age_control, v.from_code, v.into_code), country_control = country_control || public._control_into(country_control, v.from_code, v.into_code), gender_control = gender_control || public._control_into(gender_control, v.from_code, v.into_code), language_control = language_control || public._control_into(language_control, v.from_code, v.into_code) WHERE topics_id = v.content_id;
  ELSE
    UPDATE public.topic_category_table SET topic_category_identity = topic_category_identity || jsonb_build_object(v.into_code, v.words ->> 'text'), approval_status = approval_status || jsonb_build_object(v.into_code, 'Approval.approved'),
           age_control = age_control || public._control_into(age_control, v.from_code, v.into_code), country_control = country_control || public._control_into(country_control, v.from_code, v.into_code), gender_control = gender_control || public._control_into(gender_control, v.from_code, v.into_code), language_control = language_control || public._control_into(language_control, v.from_code, v.into_code) WHERE topic_category_id = v.content_id;
  END IF;
  UPDATE public.content_translation_table SET state = 'approved', reason = NULL, checked_by = v_me, checked_at = now() WHERE translation_id = p_id;
  RETURN jsonb_build_object('status', 'Translate.approved');
END $function$

