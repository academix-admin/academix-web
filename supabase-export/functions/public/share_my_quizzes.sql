-- schema:   public
-- function: share_my_quizzes()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
$function$

