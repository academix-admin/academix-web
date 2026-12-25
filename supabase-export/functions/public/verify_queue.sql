-- schema:   public
-- function: verify_queue(p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.verify_queue(p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Verify.ok', 'waiting', (SELECT count(*) FROM verify_request_table WHERE status = 'waiting'),
    'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', r.verify_request_id, 'kind', r.kind, 'link', r.link, 'number', r.number, 'at', r.created_at, 'code', _verify_code(r.users_id),
        'user', r.users_id, 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'mine', r.users_id = auth.uid(),
        'followers', (SELECT count(*) FROM users_followers_table f WHERE f.users_creator_id = r.users_id), 'quizzes', (SELECT count(*) FROM feed_quiz_table f WHERE f.maker = r.users_id AND f.hidden_at IS NULL),
        'declined', (SELECT count(*) FROM verify_request_table o WHERE o.users_id = r.users_id AND o.status = 'declined')) ORDER BY r.created_at)
      FROM (SELECT * FROM verify_request_table WHERE status = 'waiting' ORDER BY created_at LIMIT greatest(1, least(coalesce(p_limit, 20), 50))) r JOIN users_table u USING (users_id)), '[]'));
END $function$

