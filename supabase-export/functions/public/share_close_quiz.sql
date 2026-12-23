-- schema:   public
-- function: share_close_quiz(p_quiz_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
