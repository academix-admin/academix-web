-- schema:   public
-- function: _feed_take_events(p_uid uuid, p_events jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_take_events(p_uid uuid, p_events jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE e jsonb; v_id uuid; f feed_quiz_table; v_new boolean; v_uuid text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
  IF jsonb_typeof(p_events) IS DISTINCT FROM 'array' THEN RETURN; END IF;
  FOR e IN SELECT v FROM jsonb_array_elements(p_events) WITH ORDINALITY a(v, o) WHERE o <= 100 AND jsonb_typeof(v) = 'object' AND v ->> 'q' ~ v_uuid ORDER BY o LOOP
    v_id := (e ->> 'q')::uuid;
    IF e ->> 'k' = 'answer' THEN
      IF e ->> 'o' ~ v_uuid THEN PERFORM _feed_answer(p_uid, v_id, (e ->> 'o')::uuid); END IF;
      CONTINUE;
    END IF;
    SELECT x.* INTO f FROM feed_quiz_table x JOIN share_question_table q USING (share_quiz_id) WHERE q.share_question_id = v_id;
    CONTINUE WHEN f.share_quiz_id IS NULL OR e ->> 'k' NOT IN ('show', 'skip');
    -- [_search_02] seen again counts from now: a question passed over used to come back first on every visit once three days had gone.
    INSERT INTO feed_seen_table AS s (users_id, share_question_id, share_quiz_id) VALUES (p_uid, v_id, f.share_quiz_id)
      ON CONFLICT (users_id, share_question_id) DO UPDATE SET seen_at = now() WHERE s.seen_at < now() - interval '1 hour' RETURNING xmax = 0 INTO v_new;
    CONTINUE WHEN v_new IS NOT TRUE OR f.maker = p_uid;
    INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'show');
    IF e ->> 'k' = 'skip' THEN
      INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'skip');
      PERFORM _feed_taste_quiz(p_uid, f, -0.6);
    END IF;
  END LOOP;
END $function$

