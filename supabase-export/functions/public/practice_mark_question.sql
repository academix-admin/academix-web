-- schema:   public
-- function: practice_mark_question(p_locale text, p_question_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_mark_question(p_locale text, p_question_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_service boolean := coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres');
        v_q questions_table;
BEGIN
  IF NOT v_service AND (v_user IS NULL OR public.is_guest()) THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_question_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  IF NOT v_service AND (SELECT translation FROM translate(v_q.questions_created_by, p_locale)) IS DISTINCT FROM v_user::text THEN
    RETURN jsonb_build_object('status', 'Practice.not_yours');
  END IF;
  IF v_q.questions_bank = 'practice' THEN
    RETURN jsonb_build_object('status', 'Practice.marked');
  END IF;
  UPDATE questions_table SET questions_bank = 'practice' WHERE questions_id = p_question_id;
  RETURN jsonb_build_object('status', 'Practice.marked');
END;
$function$

