-- schema:   public
-- function: share_review(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_review(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_attempt uuid;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND OR v_uid IS NULL THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  SELECT share_attempt_id INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid AND share_attempt_done IS NOT NULL;
  IF v_quiz.share_quiz_owner <> v_uid AND (v_quiz.share_quiz_status <> 'closed' OR v_attempt IS NULL) THEN
    RAISE EXCEPTION 'share_review_locked';
  END IF;

  RETURN (
    SELECT jsonb_agg(jsonb_build_object(
             'body', q.share_question_body,
             'options', (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body,
                                                             'correct', o.share_option_is_correct)
                                          ORDER BY o.share_option_position)
                           FROM public.share_option_table o WHERE o.share_question_id = q.share_question_id),
             'chosen', (SELECT a.share_option_id FROM public.share_answer_table a
                         WHERE a.share_attempt_id = v_attempt AND a.share_question_id = q.share_question_id))
           ORDER BY q.share_question_position)
      FROM public.share_question_table q
     WHERE q.share_quiz_id = v_quiz.share_quiz_id);
END;
$function$

