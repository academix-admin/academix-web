-- schema:   public
-- function: picture_desk(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.picture_desk(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Pictures.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Pictures.ok',
    'chosen', coalesce((SELECT jsonb_agg(jsonb_build_object('kind', n.kind, 'key', n.key, 'picture', n.picture, 'beat', n.beat, 'by', u.users_username, 'at', n.set_at) ORDER BY n.choice_id DESC)
      FROM (SELECT DISTINCT ON (kind, key) * FROM picture_desk_table ORDER BY kind, key, choice_id DESC) n JOIN users_table u ON u.users_id = n.set_by), '[]'),
    'topics', coalesce((SELECT jsonb_agg(x.name ORDER BY x.name) FROM (SELECT DISTINCT (SELECT translation FROM translate(t.topics_identity, p_locale)) AS name FROM topics_table t WHERE t.topics_visible LIMIT 1000) x WHERE x.name IS NOT NULL), '[]'),
    'quizzes', coalesce((SELECT jsonb_agg(jsonb_build_object('id', f.share_quiz_id, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'scene', f.scene, 'beat', f.beat) ORDER BY f.published_at DESC)
      FROM (SELECT * FROM feed_quiz_table WHERE hidden_at IS NULL ORDER BY published_at DESC LIMIT 300) f JOIN share_quiz_table s USING (share_quiz_id)), '[]'));
END $function$

