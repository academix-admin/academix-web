-- schema:   public
-- function: share_get_quiz(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_get_quiz(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_attempt public.share_attempt_table;
  v_me jsonb := NULL;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  IF v_uid IS NOT NULL THEN
    SELECT * INTO v_attempt FROM public.share_attempt_table
     WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid;
    v_me := jsonb_build_object(
      'is_owner', v_quiz.share_quiz_owner = v_uid,
      'attempt', CASE WHEN v_attempt.share_attempt_id IS NULL THEN NULL ELSE jsonb_build_object(
        'attempt_id', v_attempt.share_attempt_id,
        'done', v_attempt.share_attempt_done IS NOT NULL,
        'correct', v_attempt.share_attempt_correct,
        'ms', v_attempt.share_attempt_ms,
        'rank', CASE WHEN v_attempt.share_attempt_done IS NULL THEN NULL ELSE public._share_rank(v_attempt) END)
      END);
  END IF;

  RETURN jsonb_build_object(
    'quiz_id', v_quiz.share_quiz_id,
    'code', v_quiz.share_quiz_code,
    'title', v_quiz.share_quiz_title,
    'cover', v_quiz.share_quiz_cover,
    'seconds', v_quiz.share_quiz_seconds,
    'status', v_quiz.share_quiz_status,
    'questions', (SELECT count(*) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
    'plays', v_quiz.share_quiz_plays,
    'created_at', v_quiz.share_quiz_created_at,
    'owner', (SELECT jsonb_build_object('username', u.users_username, 'names', u.users_names, 'image', u.users_image, 'seal', public._seal(u.users_id))
                FROM public.users_table u WHERE u.users_id = v_quiz.share_quiz_owner),
    'me', v_me);
END;
$function$

