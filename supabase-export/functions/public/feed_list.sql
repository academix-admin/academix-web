-- schema:   public
-- function: feed_list(p_locale text, p_kind text, p_maker uuid, p_before timestamp with time zone)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_list(p_locale text DEFAULT 'en'::text, p_kind text DEFAULT 'saved'::text, p_maker uuid DEFAULT NULL::uuid, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); v_rows jsonb; v_last timestamptz;
BEGIN
  SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, lower(left(p_locale, 2))) ORDER BY x.at DESC), '[]'), min(x.at) INTO v_rows, v_last FROM (
    SELECT f.share_quiz_id, CASE WHEN p_kind = 'saved' THEN m.created_at ELSE f.published_at END AS at
      FROM feed_quiz_table f LEFT JOIN feed_mark_table m ON m.share_quiz_id = f.share_quiz_id AND m.users_id = v_uid AND m.kind = 'save'
     WHERE f.hidden_at IS NULL AND CASE p_kind WHEN 'saved' THEN m.users_id IS NOT NULL WHEN 'mine' THEN f.maker = v_uid ELSE f.maker = p_maker END
       AND (p_before IS NULL OR CASE WHEN p_kind = 'saved' THEN m.created_at ELSE f.published_at END < p_before)
     ORDER BY 2 DESC LIMIT 20) x;
  RETURN jsonb_build_object('status', 'Feed.ok', 'quizzes', v_rows, 'before', CASE WHEN jsonb_array_length(v_rows) = 20 THEN v_last END);
END $function$

