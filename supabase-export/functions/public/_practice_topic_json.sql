-- schema:   public
-- function: _practice_topic_json(p_topic uuid, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_topic_json(p_topic uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('topics_id', t.topics_id, 'topics_identity', (SELECT translation FROM translate(t.topics_identity, p_locale)), 'topics_image', t.topics_image)
  FROM topics_table t WHERE t.topics_id = p_topic
$function$

