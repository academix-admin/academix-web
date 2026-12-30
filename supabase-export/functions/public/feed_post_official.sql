-- schema:   public
-- function: feed_post_official(p_title text, p_topic text, p_questions jsonb, p_locale text, p_style text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_post_official(p_title text, p_topic text, p_questions jsonb, p_locale text DEFAULT 'en'::text, p_style text DEFAULT 'quick'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_owner uuid := (SELECT official FROM feed_setting_table); v jsonb;
BEGIN
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  IF EXISTS (SELECT 1 FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) WHERE f.maker = v_owner AND f.locale = p_locale AND s.share_quiz_title = btrim(p_title)) THEN
    RETURN jsonb_build_object('status', 'Feed.already');
  END IF;
  v := _share_insert_quiz(v_owner, p_title, p_questions, _feed_seconds(p_style), NULL, 5);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, p_topic, p_topic, p_topic, p_locale, NULL);
  UPDATE feed_quiz_table SET checked_at = now(), style = p_style WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
  RETURN jsonb_build_object('status', 'Feed.ok', 'quiz', v ->> 'quiz_id', 'code', v ->> 'code');
END $function$

