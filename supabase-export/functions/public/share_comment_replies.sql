-- schema:   public
-- function: share_comment_replies(p_comment_id uuid, p_after timestamp with time zone, p_after_id uuid, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_comment_replies(p_comment_id uuid, p_after timestamp with time zone DEFAULT NULL::timestamp with time zone, p_after_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 50));
  v_rows jsonb;
  v_more boolean;
BEGIN
  SELECT q.share_quiz_owner INTO v_owner
    FROM public.share_comment_table c
    JOIN public.share_quiz_table q ON q.share_quiz_id = c.share_quiz_id
   WHERE c.share_comment_id = p_comment_id
     AND c.share_comment_parent IS NULL
     AND c.share_comment_hidden IS NULL
     AND q.share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  WITH page AS (
    SELECT r.*, u.users_username, u.users_image, t.users_username AS reply_to_name
      FROM public.share_comment_table r
      JOIN public.users_table u ON u.users_id = r.share_comment_author
      LEFT JOIN public.users_table t ON t.users_id = r.share_comment_reply_to
     WHERE r.share_comment_parent = p_comment_id
       AND r.share_comment_hidden IS NULL
       AND (p_after IS NULL OR (r.share_comment_created, r.share_comment_id) > (p_after, coalesce(p_after_id, '00000000-0000-0000-0000-000000000000'::uuid)))
     ORDER BY r.share_comment_created, r.share_comment_id
     LIMIT v_limit + 1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', share_comment_id,
           'parent', share_comment_parent,
           'name', users_username,
           'image', users_image,
           'body', share_comment_body,
           'reply_to', reply_to_name,
           'created_at', share_comment_created,
           'mine', share_comment_author = v_uid,
           'by_maker', share_comment_author = v_owner)
           ORDER BY share_comment_created, share_comment_id) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM (SELECT page.*, row_number() OVER (ORDER BY share_comment_created, share_comment_id) AS rn FROM page) p;

  RETURN jsonb_build_object('rows', v_rows, 'more', coalesce(v_more, false));
END;
$function$

