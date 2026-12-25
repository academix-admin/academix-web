-- schema:   public
-- function: feed_topics(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_topics(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account();
BEGIN
  RETURN jsonb_build_object('status', 'Feed.ok', 'chosen', EXISTS (SELECT 1 FROM feed_taste_table WHERE users_id = v_uid AND picked),
    'topics', (SELECT jsonb_agg(jsonb_build_object('key', t.feed_topic, 'name', coalesce(t.names ->> p_locale, t.names ->> 'en'), 'picked', coalesce(w.picked, false),
        'weight', coalesce(w.weight, 0)) ORDER BY t.position) FROM feed_topic_table t LEFT JOIN feed_taste_table w ON w.feed_topic = t.feed_topic AND w.users_id = v_uid WHERE t.active));
END $function$

