-- schema:   public
-- function: feed_mark(p_quiz uuid, p_kind text, p_on boolean, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_mark(p_quiz uuid, p_kind text, p_on boolean DEFAULT true, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); f feed_quiz_table; v_by numeric; v_reports int;
BEGIN
  SELECT * INTO f FROM feed_quiz_table WHERE share_quiz_id = p_quiz;
  IF f.share_quiz_id IS NULL OR p_kind NOT IN ('like', 'save', 'share', 'play', 'hide', 'report') THEN RETURN jsonb_build_object('status', 'Feed.gone'); END IF;
  v_by := CASE p_kind WHEN 'like' THEN 1.5 WHEN 'save' THEN 1 WHEN 'share' THEN 2 WHEN 'play' THEN 2 WHEN 'hide' THEN -3 ELSE 0 END;
  IF p_on THEN
    INSERT INTO feed_mark_table (users_id, share_quiz_id, kind, state_code, note) VALUES (v_uid, p_quiz, p_kind, _feed_state(), left(p_note, 200)) ON CONFLICT DO NOTHING;
  ELSIF p_kind IN ('like', 'save', 'hide') THEN
    DELETE FROM feed_mark_table WHERE users_id = v_uid AND share_quiz_id = p_quiz AND kind = p_kind;
    v_by := -v_by;
  ELSE RETURN jsonb_build_object('status', 'Feed.ok');
  END IF;
  IF FOUND AND f.maker <> v_uid THEN
    IF p_kind IN ('like', 'save', 'share') THEN INSERT INTO feed_event_table (share_quiz_id, kind, n) VALUES (p_quiz, p_kind, CASE WHEN p_on THEN 1 ELSE -1 END); END IF;
    PERFORM _feed_taste(v_uid, f.feed_topic, v_by);
  END IF;
  -- Five different people: out of the feed until a person looks (never for one Academix has checked).
  IF p_kind = 'report' AND f.checked_at IS NULL AND f.hidden_at IS NULL THEN
    SELECT count(*) INTO v_reports FROM feed_mark_table WHERE share_quiz_id = p_quiz AND kind = 'report';
    IF v_reports >= 5 THEN UPDATE feed_quiz_table SET hidden_at = now(), hidden_why = 'reports' WHERE share_quiz_id = p_quiz; END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'on', p_on);
END $function$

