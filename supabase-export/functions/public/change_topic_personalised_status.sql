-- schema:   public
-- function: change_topic_personalised_status(p_topic_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.change_topic_personalised_status(p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
    v_user_id         uuid := auth.uid();
    v_is_personalised boolean;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN jsonb_build_object('status', 'PersonalisedStatus.error');
    END IF;

    IF NOT EXISTS (SELECT 1 FROM topics_table WHERE topics_id = p_topic_id) THEN
        RETURN jsonb_build_object('status', 'PersonalisedStatus.error');
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM personalized_table
        WHERE users_id = v_user_id AND topics_id = p_topic_id
    ) INTO v_is_personalised;

    IF v_is_personalised THEN
        DELETE FROM personalized_table
        WHERE users_id = v_user_id AND topics_id = p_topic_id;
        RETURN jsonb_build_object('status', 'PersonalisedStatus.removed');
    ELSE
        INSERT INTO personalized_table (users_id, topics_id)
        VALUES (v_user_id, p_topic_id)
        ON CONFLICT DO NOTHING;
        RETURN jsonb_build_object('status', 'PersonalisedStatus.added');
    END IF;

EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('status', 'PersonalisedStatus.error');
END;
$function$

