-- schema:   public
-- function: report_answer(p_locale text, p_questions_id uuid, p_pool_id uuid, p_reason text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.report_answer(p_locale text, p_questions_id uuid, p_pool_id uuid, p_reason text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02 (5.4e rule 4): "Report this answer". Only someone who answered the question can report it:
-- a member of a finished game it was in (p_pool_id), or in their own practice (p_pool_id null). One
-- report per person per question, 10 a day. Reports from 3 different players in 7 days pause the
-- question in paid games until an administrator decides.
DECLARE v_user uuid := auth.uid(); v_id uuid; v_recent int; v_paused boolean := false;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Report.sign_in');
  END IF;
  IF p_reason NOT IN ('Report.wrong_answer', 'Report.two_answers', 'Report.out_of_date', 'Report.unclear', 'Report.other') THEN
    RETURN jsonb_build_object('status', 'Report.bad_reason');
  END IF;
  IF p_reason = 'Report.other' AND length(btrim(COALESCE(p_note, ''))) < 5 THEN
    RETURN jsonb_build_object('status', 'Report.need_note');
  END IF;
  IF p_pool_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM pools_table pt
      JOIN pools_members_table m ON m.pools_id = pt.pools_id AND m.users_id = v_user
      JOIN pools_question_table pqt ON pqt.pools_id = pt.pools_id AND pqt.questions_id = p_questions_id
      WHERE pt.pools_id = p_pool_id AND pt.pools_completed_at IS NOT NULL AND btrim(pt.pools_completed_at) <> ''
    ) THEN
      RETURN jsonb_build_object('status', 'Report.not_allowed');
    END IF;
  ELSIF NOT EXISTS (
    SELECT 1 FROM practice_answer_table pa JOIN practice_round_table pr ON pr.practice_round_id = pa.practice_round_id
    WHERE pa.questions_id = p_questions_id AND pr.users_id = v_user AND pa.answered_at IS NOT NULL
  ) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  IF (SELECT count(*) FROM answer_report_table WHERE users_id = v_user AND created_at > now() - interval '1 day') >= 10 THEN
    RETURN jsonb_build_object('status', 'Report.too_many');
  END IF;

  INSERT INTO answer_report_table (questions_id, users_id, pools_id, reason, note, locale)
  VALUES (p_questions_id, v_user, p_pool_id, p_reason, NULLIF(left(btrim(COALESCE(p_note, '')), 300), ''), p_locale)
  ON CONFLICT (questions_id, users_id) DO NOTHING
  RETURNING answer_report_id INTO v_id;
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('status', 'Report.already');
  END IF;

  SELECT count(DISTINCT users_id) INTO v_recent FROM answer_report_table
  WHERE questions_id = p_questions_id AND report_status = 'open' AND created_at > now() - interval '7 days';
  IF v_recent >= 3 THEN
    UPDATE questions_table SET questions_suspended_at = now()
    WHERE questions_id = p_questions_id AND questions_suspended_at IS NULL AND questions_pulled_at IS NULL;
    v_paused := FOUND;
  END IF;
  RETURN jsonb_build_object('status', 'Report.sent', 'paused', v_paused);
END;
$function$

