-- _media_02: a question's picture and its options' pictures come from the writer's own stored pictures (_media_01), and stay as
-- they were once a reviewer approved the question. Before this any web address was accepted, and at any time.
-- No signature changes. App versions from before 26 Dec stored these elsewhere: their picture is refused, the question itself is kept.
BEGIN;
CREATE OR REPLACE FUNCTION public.update_question_image(p_locale text, p_question_id uuid, p_image_path text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    update_count INTEGER;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN FALSE;
    END IF;

    -- _media_02: only a picture this person stored themselves (it can never change after), or none.
    IF p_image_path IS NOT NULL AND NOT public.picture_is_mine(p_image_path) THEN
        RETURN FALSE;
    END IF;

    UPDATE questions_table
    SET questions_image = p_image_path
    WHERE questions_id = p_question_id
      AND (SELECT translation::uuid FROM translate(questions_created_by, p_locale)) = v_user_id
      AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(approval_status) a WHERE a.value = 'Approval.approved');  -- what was checked stays

    GET DIAGNOSTICS update_count = ROW_COUNT;
    RETURN update_count > 0;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_option_image(p_locale text, p_option_id uuid, p_image_path text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    update_count INTEGER;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN FALSE;
    END IF;

    -- _media_02: only a picture this person stored themselves (it can never change after), or none.
    IF p_image_path IS NOT NULL AND NOT public.picture_is_mine(p_image_path) THEN
        RETURN FALSE;
    END IF;

    UPDATE options_table AS o
    SET options_image = p_image_path
    WHERE o.options_id = p_option_id
      AND EXISTS (
          SELECT 1
          FROM questions_table q
          WHERE q.questions_id = o.questions_id
            AND (SELECT translation::uuid FROM translate(q.questions_created_by, p_locale)) = v_user_id
            AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(q.approval_status) a WHERE a.value = 'Approval.approved')
      );

    GET DIAGNOSTICS update_count = ROW_COUNT;
    RETURN update_count > 0;
END;
$function$;

COMMIT;
