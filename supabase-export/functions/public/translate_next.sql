-- schema:   public
-- function: translate_next(p_skip uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.translate_next(p_skip uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_me uuid := public._translator(); v_into text; v_from text; v_id uuid; v_kind text; v_content uuid; v_topic uuid; v_try int; v_waiting int; v_today int;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('translate:' || v_me, 0));
  v_into := public._my_language(v_me);
  SELECT from_code INTO v_from FROM content_translator_table WHERE users_id = v_me;
  IF v_from IS NULL OR v_into IS NULL OR v_from = v_into THEN RETURN jsonb_build_object('status', 'Translate.pick_language'); END IF;
  IF p_skip IS NOT NULL THEN UPDATE content_translation_table SET state = 'left' WHERE translation_id = p_skip AND users_id = v_me AND state = 'taken'; END IF;
  -- Not touched for an hour: somebody else may have it.
  UPDATE content_translation_table SET state = 'left' WHERE state = 'taken' AND users_id <> v_me AND into_code = v_into AND taken_at < now() - interval '1 hour';
  SELECT translation_id INTO v_id FROM content_translation_table WHERE users_id = v_me AND state = 'taken' AND into_code = v_into AND from_code = v_from AND public._translation_open(kind, content_id, from_code, into_code) ORDER BY taken_at DESC LIMIT 1;
  IF v_id IS NOT NULL THEN RETURN jsonb_build_object('status', 'Translate.next', 'item', public._translation_card(v_id)); END IF;

  SELECT count(*) FILTER (WHERE state = 'waiting'), count(*) FILTER (WHERE taken_at > now() - interval '1 day') INTO v_waiting, v_today FROM content_translation_table WHERE users_id = v_me;
  IF NOT public._translator_proven(v_me) AND v_waiting >= public._translate_cfg('translate_prove', 5) THEN RETURN jsonb_build_object('status', 'Translate.wait_for_check'); END IF;
  IF v_today >= public._translate_cfg('translate_daily', 60) THEN RETURN jsonb_build_object('status', 'Translate.enough_today'); END IF;

  FOR v_try IN 1..6 LOOP
    v_content := NULL;
    SELECT 'category', c.topic_category_id, NULL::uuid INTO v_kind, v_content, v_topic FROM topic_category_table c
     WHERE NOT c.topic_category_identity ? v_into AND public._translation_open('category', c.topic_category_id, v_from, v_into)
       AND NOT EXISTS (SELECT 1 FROM content_translation_table t WHERE t.kind = 'category' AND t.content_id = c.topic_category_id AND t.into_code = v_into AND (t.users_id = v_me OR t.state IN ('taken', 'waiting', 'approved')))
     ORDER BY random() LIMIT 1;
    IF v_content IS NULL THEN
      SELECT 'topic', x.topics_id, NULL::uuid INTO v_kind, v_content, v_topic FROM (
        SELECT t0.topics_id FROM topics_table t0 LEFT JOIN topic_count_table k ON k.topics_id = t0.topics_id
         WHERE NOT t0.topics_identity ? v_into AND public._translation_open('topic', t0.topics_id, v_from, v_into)
           AND NOT EXISTS (SELECT 1 FROM content_translation_table t WHERE t.kind = 'topic' AND t.content_id = t0.topics_id AND t.into_code = v_into AND (t.users_id = v_me OR t.state IN ('taken', 'waiting', 'approved')))
         ORDER BY k.games DESC NULLS LAST LIMIT 10) x ORDER BY random() LIMIT 1;
    END IF;
    IF v_content IS NULL THEN
      -- Most played topics first; a few at once, so two people rarely reach for the same one.
      SELECT 'question', x.questions_id, x.topics_id INTO v_kind, v_content, v_topic FROM (
        SELECT q.questions_id, q.topics_id FROM topic_count_table k JOIN questions_table q ON q.topics_id = k.topics_id
         WHERE NOT q.questions_identity ? v_into AND public._translation_open('question', q.questions_id, v_from, v_into)
           AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) m WHERE m.value = v_me::text)
           AND NOT EXISTS (SELECT 1 FROM content_translation_table t WHERE t.kind = 'question' AND t.content_id = q.questions_id AND t.into_code = v_into AND (t.users_id = v_me OR t.state IN ('taken', 'waiting', 'approved')))
         ORDER BY k.games DESC, k.topics_id LIMIT 20) x ORDER BY random() LIMIT 1;
    END IF;
    IF v_content IS NULL THEN RETURN jsonb_build_object('status', 'Translate.none'); END IF;
    INSERT INTO content_translation_table (kind, content_id, topics_id, from_code, into_code, users_id) VALUES (v_kind, v_content, v_topic, v_from, v_into, v_me)
    ON CONFLICT (kind, content_id, into_code) WHERE state IN ('taken', 'waiting', 'approved') DO NOTHING RETURNING translation_id INTO v_id;
    IF v_id IS NOT NULL THEN RETURN jsonb_build_object('status', 'Translate.next', 'item', public._translation_card(v_id)); END IF;
  END LOOP;
  RETURN jsonb_build_object('status', 'Translate.busy');
END $function$

