-- schema:   public
-- function: reel_desk()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_desk()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _may('numbers') THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  RETURN (SELECT jsonb_build_object('status', 'Reel.ok', 'daily', s.daily, 'questions', s.questions, 'instagram', s.instagram_name, 'until', s.key_until, 'note', s.note,
    'reels', coalesce((SELECT jsonb_agg(jsonb_build_object('reel', r.reel, 'title', r.title, 'kind', r.kind, 'caption', r.caption, 'goes', r.goes, 'video', r.video, 'cover', r.cover, 'seconds', r.seconds, 'bytes', r.bytes, 'at', r.made_at,
        'posts', coalesce((SELECT jsonb_object_agg(p.place, jsonb_build_object('state', p.state, 'url', p.url, 'why', p.why, 'by_hand', p.by_hand, 'at', coalesce(p.done_at, p.asked_at)))
                             FROM (SELECT DISTINCT ON (place) * FROM reel_post_table x WHERE x.reel = r.reel ORDER BY place, asked_at DESC) p), '{}')) ORDER BY r.made_at DESC, r.reel)
      FROM (SELECT * FROM reel_table WHERE gone_at IS NULL ORDER BY made_at DESC, reel LIMIT 200) r), '[]'),
    'pictures', coalesce((SELECT jsonb_agg(jsonb_build_object('body', x.share_question_body, 'state', x.state, 'url', x.url, 'why', x.why, 'at', coalesce(x.done_at, x.asked_at)) ORDER BY x.asked_at DESC)
      FROM (SELECT p.*, q.share_question_body FROM reel_post_table p JOIN share_question_table q ON q.share_question_id = p.question ORDER BY p.asked_at DESC LIMIT 5) x), '[]'),
    'line', (SELECT coalesce(jsonb_agg(reel ORDER BY asked_at), '[]') FROM reel_post_table WHERE state = 'line')) FROM reel_setting_table s);
END $function$

