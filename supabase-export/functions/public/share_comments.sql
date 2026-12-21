-- schema:   public
-- function: share_comments(p_code text, p_before timestamp with time zone, p_before_id uuid, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_comments(p_code text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_limit int := greatest(1, least(coalesce(p_limit, 30), 50));
  v_rows jsonb;
  v_more boolean;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  WITH page AS (
    SELECT c.*, u.users_username, u.users_image,
           (SELECT count(*) FROM public.share_comment_table r
             WHERE r.share_comment_parent = c.share_comment_id AND r.share_comment_hidden IS NULL) AS replies
      FROM public.share_comment_table c
      JOIN public.users_table u ON u.users_id = c.share_comment_author
     WHERE c.share_quiz_id = v_quiz.share_quiz_id
       AND c.share_comment_parent IS NULL
       AND c.share_comment_hidden IS NULL
       AND (p_before IS NULL OR (c.share_comment_created, c.share_comment_id) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
     ORDER BY c.share_comment_created DESC, c.share_comment_id DESC
     LIMIT v_limit + 1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', share_comment_id,
           'name', users_username,
           'image', users_image,
           'body', share_comment_body,
           'created_at', share_comment_created,
           'mine', share_comment_author = v_uid,
           'by_maker', share_comment_author = v_quiz.share_quiz_owner,
           'replies', replies)
           ORDER BY share_comment_created DESC, share_comment_id DESC) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM (SELECT page.*, row_number() OVER (ORDER BY share_comment_created DESC, share_comment_id DESC) AS rn FROM page) p;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'more', coalesce(v_more, false),
    'can_post', v_uid IS NOT NULL AND NOT public.is_guest()
                AND EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid),
    'is_maker', v_uid IS NOT NULL AND v_uid = v_quiz.share_quiz_owner);
END;
$function$;
