-- schema:   public
-- function: feed_make(p_title text, p_questions jsonb, p_topic text, p_scene text, p_beat text, p_locale text, p_seconds integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_make(p_title text, p_questions jsonb, p_topic text, p_scene text, p_beat text, p_locale text DEFAULT 'en'::text, p_seconds integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); v jsonb;
BEGIN
  IF (SELECT count(*) FROM share_quiz_table WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= 10 THEN RAISE EXCEPTION 'share_quiz_limit'; END IF;
  v := _share_insert_quiz(v_uid, p_title, p_questions, p_seconds, NULL, 1);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_uid, p_topic, p_scene, p_beat, p_locale, _feed_state());
  RETURN v || jsonb_build_object('status', 'Feed.ok');
END $function$

