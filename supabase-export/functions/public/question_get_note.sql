-- schema:   public
-- function: question_get_note(p_locale text, p_questions_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.question_get_note(p_locale text, p_questions_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_01: the note as its writer sees it on their question (this language exactly), and whether it
-- can still change (see question_set_note).
DECLARE v_user uuid := auth.uid(); v_q questions_table; v_expl text; v_src text; v_approved boolean;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Note.sign_in');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_questions_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Note.not_found');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_created_by) c WHERE c.value = v_user::text) THEN
    RETURN jsonb_build_object('status', 'Note.not_yours');
  END IF;
  v_expl := NULLIF(btrim(COALESCE(v_q.questions_explanation->>p_locale, '')), '');
  v_src := NULLIF(btrim(COALESCE(v_q.questions_source, '')), '');
  v_approved := (v_q.approval_status->>p_locale) = 'Approval.approved';
  RETURN jsonb_build_object('status', 'Note.ok', 'explanation', v_expl, 'source', v_src, 'approved', v_approved,
                            'questions_text', (SELECT translation FROM translate(v_q.questions_identity, p_locale)),
                            'topics_id', v_q.topics_id,
                            'editable', NOT (v_approved AND v_expl IS NOT NULL AND v_src IS NOT NULL));
END;
$function$

