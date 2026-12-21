-- schema:   public
-- function: change_creator_follow_status(p_creator_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.change_creator_follow_status(p_creator_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
    v_user_id      uuid := auth.uid();
    v_is_following boolean;
BEGIN
    -- Unauthenticated callers have no identity to act as. (anon no longer holds EXECUTE either;
    -- this is the second layer, not the only one.)
    IF v_user_id IS NULL THEN
        RETURN jsonb_build_object('status', 'FollowStatus.error', 'error', 'Unauthorized');
    END IF;

    IF v_user_id = p_creator_id THEN
        RETURN jsonb_build_object('status', 'FollowStatus.self_blocked');
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_creator_id) THEN
        RETURN jsonb_build_object('status', 'FollowStatus.error', 'error', 'Creator does not exists');
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM users_followers_table
        WHERE users_id = v_user_id AND users_creator_id = p_creator_id
    ) INTO v_is_following;

    IF v_is_following THEN
        DELETE FROM users_followers_table
        WHERE users_id = v_user_id AND users_creator_id = p_creator_id;
        RETURN jsonb_build_object('status', 'FollowStatus.unfollowed');
    ELSE
        -- ON CONFLICT DO NOTHING: two simultaneous taps must not error, just settle as followed.
        INSERT INTO users_followers_table (users_id, users_creator_id)
        VALUES (v_user_id, p_creator_id)
        ON CONFLICT DO NOTHING;
        RETURN jsonb_build_object('status', 'FollowStatus.followed');
    END IF;

EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('status', 'FollowStatus.error', 'error', SQLERRM);
END;
$function$

