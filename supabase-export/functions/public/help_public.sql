-- schema:   public
-- function: help_public(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_public(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object(
    'articles', (SELECT coalesce(jsonb_agg(jsonb_build_object('slug', slug, 'topic', topic, 'goes', goes, 'title', coalesce(title ->> p_locale, title ->> 'en'), 'body', coalesce(body ->> p_locale, body ->> 'en')) ORDER BY rank), '[]') FROM help_article_table WHERE live),
    'status', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', status_id, 'level', level, 'words', coalesce(words ->> p_locale, words ->> 'en'), 'at', started_at, 'ended', ended_at) ORDER BY ended_at DESC NULLS FIRST, started_at DESC), '[]') FROM help_status_table WHERE ended_at IS NULL OR ended_at > now() - interval '1 day'),
    'team', (SELECT coalesce(jsonb_agg(jsonb_build_object('name', shown_name, 'image', users_image, 'on', here)), '[]') FROM (SELECT a.shown_name, u.users_image, coalesce(a.on_duty AND a.seen_at > now() - interval '15 minutes', false) AS here FROM help_agent_table a JOIN users_table u USING (users_id) WHERE a.active ORDER BY 3 DESC, a.seen_at DESC NULLS LAST LIMIT 4) f),
    'minutes', (SELECT CASE WHEN count(*) >= 5 THEN ceil(percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM first - created_at)) / 60) END
       FROM (SELECT t.created_at, (SELECT min(l.created_at) FROM tell_us_line_table l WHERE l.tell_id = t.tell_id AND l.team AND NOT l.note) AS first FROM tell_us_table t WHERE t.created_at > now() - interval '30 days' AND t.users_id IS NOT NULL ORDER BY t.created_at DESC LIMIT 500) w WHERE first IS NOT NULL)) $function$

