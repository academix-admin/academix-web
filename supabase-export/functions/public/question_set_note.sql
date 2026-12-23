-- schema:   public
-- function: question_set_note(p_locale text, p_questions_id uuid, p_explanation text, p_source text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.question_set_note(p_locale text, p_questions_id uuid, p_explanation text, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_01 (5.4e rule 1). The writer of a question (in any language it was written or translated in)
-- adds or changes its source and its one-line explanation in p_locale. Once the question is approved in
-- that language, what is already there stays (a gap can still be filled), so a checked note cannot be
-- swapped after the fact.
DECLARE
  v_user uuid := auth.uid();
  v_q questions_table;
  v_expl text := btrim(COALESCE(p_explanation, ''));
  v_src text := btrim(COALESCE(p_source, ''));
  v_old_expl text; v_old_src text; v_approved boolean;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Note.sign_in');
  END IF;
  IF COALESCE(p_locale, '') = '' THEN
    RETURN jsonb_build_object('status', 'Note.no_language');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_questions_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Note.not_found');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_created_by) c WHERE c.value = v_user::text) THEN
    RETURN jsonb_build_object('status', 'Note.not_yours');
  END IF;
  BEGIN
    PERFORM public.assert_can_contribute(v_user, 'public');
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('status', 'Note.not_allowed');
  END;
  IF length(v_expl) < 10 OR length(v_expl) > 240 THEN
    RETURN jsonb_build_object('status', 'Note.explanation_length', 'min', 10, 'max', 240);
  END IF;
  IF length(v_src) < 4 OR length(v_src) > 300 THEN
    RETURN jsonb_build_object('status', 'Note.source_length', 'min', 4, 'max', 300);
  END IF;

  v_old_expl := NULLIF(btrim(COALESCE(v_q.questions_explanation->>p_locale, '')), '');
  v_old_src := NULLIF(btrim(COALESCE(v_q.questions_source, '')), '');
  v_approved := (v_q.approval_status->>p_locale) = 'Approval.approved';
  IF v_approved THEN
    IF v_old_expl IS NOT NULL THEN v_expl := v_old_expl; END IF;
    IF v_old_src IS NOT NULL THEN v_src := v_old_src; END IF;
    IF v_old_expl IS NOT NULL AND v_old_src IS NOT NULL THEN
      RETURN jsonb_build_object('status', 'Note.locked', 'explanation', v_old_expl, 'source', v_old_src);
    END IF;
  END IF;

  UPDATE questions_table
  SET questions_explanation = questions_explanation || jsonb_build_object(p_locale, v_expl),
      questions_source = v_src,
      questions_updated_at = NOW()
  WHERE questions_id = p_questions_id;
  RETURN jsonb_build_object('status', 'Note.saved', 'explanation', v_expl, 'source', v_src, 'locked', v_approved);
END;
$function$;
