-- schema:   public
-- function: share_create_quiz(p_title text, p_questions jsonb, p_seconds integer, p_group_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_create_quiz(p_title text, p_questions jsonb, p_seconds integer DEFAULT 20, p_group_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  -- _try_01: a guest may make quizzes too (3 a day); an account needs its profile.
  IF v_uid IS NULL OR (NOT public.is_guest() AND NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid)) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  IF (SELECT count(*) FROM public.share_quiz_table
       WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= (CASE WHEN public.is_guest() THEN 3 ELSE 10 END) THEN
    RAISE EXCEPTION 'share_quiz_limit';
  END IF;
  -- _hosts_01: a quiz for a group is made by the group's owner.
  IF p_group_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.share_group_table WHERE share_group_id = p_group_id AND share_group_owner = v_uid AND share_group_closed_at IS NULL) THEN
    RAISE EXCEPTION 'share_group_not_yours';
  END IF;
  -- _try_02: a guest's first quiz is free to try; the next one asks them to sign up.
  IF public.is_guest() AND EXISTS (SELECT 1 FROM public.share_quiz_table WHERE share_quiz_owner = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_to_continue';
  END IF;
  RETURN public._share_insert_quiz(v_uid, p_title, p_questions, p_seconds, p_group_id, 5);
END $function$

