-- _try_02b: a guest lists and closes their own quizzes.
BEGIN;
CREATE OR REPLACE FUNCTION public.share_my_quizzes()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN  -- _try_02b: a guest sees and closes their own quizzes too
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
             'quiz_id', q.share_quiz_id,
             'code', q.share_quiz_code,
             'title', q.share_quiz_title,
             'status', q.share_quiz_status,
             'plays', q.share_quiz_plays,
             'created_at', q.share_quiz_created_at)
           ORDER BY q.share_quiz_created_at DESC)
      FROM public.share_quiz_table q
     WHERE q.share_quiz_owner = v_uid AND q.share_quiz_status <> 'hidden'), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_close_quiz(p_quiz_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN  -- _try_02b: a guest sees and closes their own quizzes too
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  UPDATE public.share_quiz_table
     SET share_quiz_status = 'closed', share_quiz_closed_at = now()
   WHERE share_quiz_id = p_quiz_id AND share_quiz_owner = v_uid AND share_quiz_status = 'open';
  IF NOT FOUND THEN
    IF EXISTS (SELECT 1 FROM public.share_quiz_table WHERE share_quiz_id = p_quiz_id AND share_quiz_owner = v_uid) THEN
      RAISE EXCEPTION 'share_closed';
    END IF;
    RAISE EXCEPTION 'share_not_owner';
  END IF;
  RETURN jsonb_build_object('quiz_id', p_quiz_id, 'status', 'closed');
END;
$function$;
COMMIT;
