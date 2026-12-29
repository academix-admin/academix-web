-- schema:   public
-- function: feed_next(p_locale text, p_mode text, p_have uuid[], p_events jsonb, p_first uuid, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_next(p_locale text DEFAULT 'en'::text, p_mode text DEFAULT 'you'::text, p_have uuid[] DEFAULT '{}'::uuid[], p_events jsonb DEFAULT '[]'::jsonb, p_first uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 6)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := _share_account(); v_state text := _feed_state(); v_limit int := greatest(1, least(coalesce(p_limit, 6), 12));
  v_locale text := lower(left(coalesce(p_locale, 'en'), 2)); v_have uuid[] := coalesce(p_have[1:200], '{}');
  v_level numeric; v_cands jsonb; v_out jsonb := '[]'; c jsonb; v_at int; v_i int; v_topic text; v_maker text; v_quizzes text[] := '{}'; v_need int; v_new boolean;
BEGIN
  PERFORM _feed_take_events(v_uid, p_events);
  SELECT CASE WHEN count(*) >= 5 THEN 100.0 * count(*) FILTER (WHERE was_right) / count(*) ELSE 65 END INTO v_level
    FROM (SELECT was_right FROM feed_seen_table WHERE users_id = v_uid AND answered_at IS NOT NULL ORDER BY seen_at DESC LIMIT 60) x;
  -- What came last on the phone, so the next is a different topic and maker.
  SELECT coalesce(f.subject, f.feed_topic), f.maker::text INTO v_topic, v_maker FROM share_question_table q JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE q.share_question_id = v_have[cardinality(v_have)];

  WITH follow AS (SELECT users_creator_id AS id FROM users_followers_table WHERE users_id = v_uid),
  taste AS (SELECT feed_topic, weight FROM feed_taste_table WHERE users_id = v_uid),
  -- [_search_02] the exact subject (accounting, not only money). An interest fades over weeks; what they are into right now counts extra.
  likes AS MATERIALIZED (SELECT subject, weight * greatest(0.35, exp(-extract(epoch FROM now() - updated_at) / 1814400.0)) + CASE WHEN weight > 0 AND updated_at > now() - interval '30 minutes' THEN 1 ELSE 0 END AS weight
                           FROM feed_subject_taste_table WHERE users_id = v_uid),
  recent AS MATERIALIZED (SELECT share_quiz_id, count(*) AS n FROM feed_seen_table WHERE users_id = v_uid AND seen_at > now() - interval '1 day' GROUP BY 1),
  ids AS (   -- a few hundred worth scoring, each found by an index
    (SELECT share_quiz_id FROM feed_quiz_table WHERE p_mode <> 'following' AND locale = v_locale AND hidden_at IS NULL ORDER BY quality DESC LIMIT 200)
    UNION (SELECT share_quiz_id FROM feed_quiz_table WHERE p_mode <> 'following' AND locale = v_locale AND hidden_at IS NULL ORDER BY published_at DESC LIMIT 60)
    UNION (SELECT x.share_quiz_id FROM taste t CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.locale = v_locale AND f.feed_topic = t.feed_topic
             AND f.hidden_at IS NULL ORDER BY f.quality DESC LIMIT 40) x WHERE p_mode <> 'following' AND t.weight > 0)
    UNION (SELECT x.share_quiz_id FROM (SELECT subject FROM likes WHERE weight > 0 ORDER BY weight DESC LIMIT 8) t CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.locale = v_locale
             AND f.subject = t.subject AND f.hidden_at IS NULL ORDER BY f.quality DESC LIMIT 40) x WHERE p_mode <> 'following')
    UNION (SELECT x.share_quiz_id FROM follow w CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.maker = w.id AND f.hidden_at IS NULL
             ORDER BY f.published_at DESC LIMIT 20) x LIMIT 300)
    UNION (SELECT p_first WHERE p_first IS NOT NULL)),
  open AS (
    SELECT f.*, n.share_question_id AS qid, n.feed_answers AS qa, n.feed_rights AS qr, n.again, coalesce(t.weight, 0) AS w, coalesce(l.weight, 0) AS sw, (f.maker IN (SELECT id FROM follow)) AS followed,
           coalesce(d.n, 0) AS tired
      FROM ids JOIN feed_quiz_table f USING (share_quiz_id) JOIN share_quiz_table sq USING (share_quiz_id) LEFT JOIN taste t ON t.feed_topic = f.feed_topic LEFT JOIN likes l ON l.subject = f.subject LEFT JOIN recent d USING (share_quiz_id)
      CROSS JOIN LATERAL (   -- its next question for this person; one they got wrong or passed over may come back after 3 days
        SELECT q.share_question_id, q.feed_answers, q.feed_rights, s.users_id IS NOT NULL AS again
          FROM share_question_table q LEFT JOIN feed_seen_table s ON s.users_id = v_uid AND s.share_question_id = q.share_question_id
         WHERE q.share_quiz_id = f.share_quiz_id AND NOT q.share_question_id = ANY (v_have)
           AND (s.users_id IS NULL OR (s.was_right IS NOT TRUE AND s.seen_at < now() - interval '3 days') OR f.share_quiz_id = p_first)
         ORDER BY s.users_id IS NOT NULL, q.share_question_position LIMIT 1) n
     WHERE f.hidden_at IS NULL AND sq.share_quiz_status = 'open' AND (f.maker <> v_uid OR f.share_quiz_id = p_first)
       AND (f.share_quiz_id = p_first OR NOT EXISTS (SELECT 1 FROM share_attempt_table a WHERE a.share_attempt_player = v_uid AND a.share_quiz_id = f.share_quiz_id AND a.share_attempt_done IS NOT NULL))   -- played whole already
       AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = v_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind IN ('hide', 'report'))),
  scored AS (
    SELECT o.*, CASE WHEN o.share_quiz_id = p_first THEN 1000 ELSE 0 END
      + CASE WHEN sw > 0 THEN sw * 1.4 ELSE sw * 1.8 END + CASE WHEN w > 0 THEN w * 0.6 ELSE w * 1.6 END + CASE WHEN followed THEN 4 ELSE 0 END + CASE WHEN state_code = v_state THEN 1.4 ELSE 0 END + quality
      + 1.6 - abs(CASE WHEN qa >= 10 THEN 100.0 * qr / qa ELSE 65 END - v_level) / 18.0
      + 1.5 * exp(-extract(epoch FROM now() - published_at) / 604800.0) + CASE WHEN shows < 50 THEN 1.2 ELSE 0 END
      + random() * 1.8 - tired * 2.5 - CASE WHEN again THEN 3 ELSE 0 END AS score
    FROM open o),
  kept AS (SELECT s.*, row_number() OVER (PARTITION BY (sw >= 1 OR w >= 2) ORDER BY score DESC) AS place FROM scored s)
  SELECT coalesce(jsonb_agg(jsonb_build_object('quiz', share_quiz_id, 'q', qid, 'topic', coalesce(subject, feed_topic), 'known', sw >= 1 OR w >= 2, 'maker', maker, 'again', again, 'first', share_quiz_id = p_first,
           'why', to_jsonb(array_remove(ARRAY[CASE WHEN w >= 1 OR sw >= 1 THEN 'topic' END, CASE WHEN followed THEN 'follow' END, CASE WHEN state_code = v_state THEN 'state' END,
             CASE WHEN plays >= 10 AND finishes * 100 / plays >= 70 THEN 'finish' END, CASE WHEN published_at > now() - interval '3 days' THEN 'new' END], NULL))) ORDER BY score DESC), '[]')
    INTO v_cands FROM kept WHERE place <= CASE WHEN sw >= 1 OR w >= 2 THEN 60 ELSE 30 END OR share_quiz_id = p_first;

  -- Best first, but never the same maker or subject twice running while there is another. Every fifth is something new to them,
  -- so one evening of accounting does not become the only thing they ever see.
  WHILE jsonb_array_length(v_out) < v_limit AND jsonb_array_length(v_cands) > 0 LOOP
    v_at := NULL; v_new := (cardinality(v_have) + jsonb_array_length(v_out)) % 5 = 4 AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_cands) x WHERE NOT (x ->> 'known')::boolean);
    FOR v_need IN REVERSE 2..0 LOOP
      FOR v_i IN 0..jsonb_array_length(v_cands) - 1 LOOP
        c := v_cands -> v_i;
        IF (c ->> 'first')::boolean OR (NOT v_new OR NOT (c ->> 'known')::boolean) AND (CASE WHEN c ->> 'topic' IS DISTINCT FROM v_topic THEN 1 ELSE 0 END + CASE WHEN c ->> 'maker' IS DISTINCT FROM v_maker THEN 1 ELSE 0 END) >= v_need THEN v_at := v_i; EXIT; END IF;
      END LOOP;
      EXIT WHEN v_at IS NOT NULL;
    END LOOP;
    c := v_cands -> v_at; v_cands := v_cands - v_at; v_topic := c ->> 'topic'; v_maker := c ->> 'maker';
    v_out := v_out || jsonb_build_array(_feed_quiz_json((c ->> 'quiz')::uuid, v_uid, v_locale) || jsonb_build_object('why', c -> 'why', 'again', c -> 'again',
      'question', (SELECT jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note,
          'percent', CASE WHEN q.feed_answers >= 10 THEN round(100.0 * q.feed_rights / q.feed_answers)::int END,
          'correct', (SELECT o.share_option_id FROM share_option_table o WHERE o.share_question_id = q.share_question_id AND o.share_option_is_correct), 'options',
          (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body) ORDER BY md5(v_uid::text || o.share_option_id::text))
             FROM share_option_table o WHERE o.share_question_id = q.share_question_id)) FROM share_question_table q WHERE q.share_question_id = (c ->> 'q')::uuid)));
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', v_out, 'following', EXISTS (SELECT 1 FROM users_followers_table WHERE users_id = v_uid));
END $function$

