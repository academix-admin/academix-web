-- schema:   public
-- function: update_category_image(p_locale text, p_category_id uuid, p_image_path text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.update_category_image(p_locale text, p_category_id uuid, p_image_path text DEFAULT NULL::text)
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

    -- _topic_01: only a picture this person stored themselves (it can never change after), or none.
    IF p_image_path IS NOT NULL AND NOT public.picture_is_mine(p_image_path) THEN
        RETURN FALSE;
    END IF;

    UPDATE topic_category_table
    SET topic_category_image = p_image_path
    WHERE topic_category_id = p_category_id
      AND (SELECT translation::uuid FROM translate(topic_category_created_by, p_locale)) = v_user_id
      AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(approval_status) a WHERE a.value = 'Approval.approved');  -- what was checked stays

    GET DIAGNOSTICS update_count = ROW_COUNT;
    RETURN update_count > 0;
END;
$function$

