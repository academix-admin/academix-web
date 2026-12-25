-- schema:   public
-- function: feed_pick(p_topics text[])
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_pick(p_topics text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account();
BEGIN
  IF coalesce(cardinality(p_topics), 0) NOT BETWEEN 1 AND 40 THEN RETURN jsonb_build_object('status', 'Feed.pick_some'); END IF;
  -- Letting go of a pick lets go of its interest too; a new pick starts at 3.
  UPDATE feed_taste_table SET picked = false, weight = least(weight, 0), updated_at = now() WHERE users_id = v_uid AND picked AND NOT feed_topic = ANY (p_topics);
  INSERT INTO feed_taste_table AS t (users_id, feed_topic, weight, picked) SELECT v_uid, feed_topic, 3, true FROM feed_topic_table WHERE active AND feed_topic = ANY (p_topics)
  ON CONFLICT (users_id, feed_topic) DO UPDATE SET picked = true, weight = greatest(t.weight, 3), updated_at = now();
  RETURN jsonb_build_object('status', 'Feed.ok');
END $function$

