-- schema:   public
-- function: evaluate_question(p_question_id uuid, p_approval_checker text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.evaluate_question(p_question_id uuid, p_approval_checker text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    time TEXT;
    sort TEXT;
    locale TEXT;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_error');
    END IF;

    -- Server-authoritative role gate: only a reviewer+ role may evaluate content.
    PERFORM public.assert_can_review(v_user_id);

    IF p_approval_checker NOT IN ('Approval.open', 'Approval.reserved', 'Approval.rejected', 'Approval.approved') THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure');
    END IF;

    SELECT LOWER(lt.language_code) INTO locale FROM users_table ut
    LEFT JOIN language_table lt ON lt.language_id = ut.language_id
    WHERE ut.users_id = v_user_id;

    IF locale IS NULL THEN
       RETURN jsonb_build_object('status', NULL, 'code', 'approval_error');
    END IF;

    -- Guard: a reviewer can only approve/reject content that actually has a submission in their
    -- OWN locale — never blindly write an approval_status entry for a locale the content was never
    -- submitted in (that would create a phantom approval with no backing translation).
    IF NOT EXISTS (
        SELECT 1 FROM questions_table
        WHERE questions_id = p_question_id
          AND questions_identity ? locale
    ) THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure');
    END IF;

    -- _trust_01 (5.4e rule 1): approval needs a source and an explanation in the reviewer's language.
    IF p_approval_checker = 'Approval.approved' AND NOT EXISTS (
        SELECT 1 FROM questions_table
        WHERE questions_id = p_question_id
          AND length(btrim(COALESCE(questions_explanation->>locale, ''))) > 0
          AND length(btrim(COALESCE(questions_source, ''))) > 0
    ) THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure', 'reason', 'needs_note');
    END IF;

    time := NOW()::TEXT;
    sort := tsid(time::timestamp);
    UPDATE questions_table
    SET
        approval_status = approval_status || jsonb_build_object(locale, p_approval_checker),
        questions_reviewed_by = COALESCE(questions_reviewed_by, '{}'::JSONB) || jsonb_build_object(locale, v_user_id),
        questions_updated_at = time,
        sort_updated_id = sort
    WHERE questions_id = p_question_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_failure');
    END IF;

    RETURN jsonb_build_object('status', p_approval_checker, 'time', time, 'sort', sort, 'code', 'approval_updated');
EXCEPTION
    WHEN OTHERS THEN
        RETURN jsonb_build_object('status', NULL, 'code', 'approval_error', 'message', SQLERRM);
END;
$function$

