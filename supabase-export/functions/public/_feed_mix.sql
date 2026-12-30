-- schema:   public
-- function: _feed_mix(p_each integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_mix(p_each integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_owner uuid := (SELECT official FROM feed_setting_table); s record; k record; v jsonb; v_ids uuid[]; v_qs jsonb; v_title text; v_made int := 0; v_left int; i int;
BEGIN
  IF v_owner IS NULL THEN RETURN '{"status": "Feed.no_official"}'; END IF;
  FOR s IN SELECT b.bank_topic_id, x.subject, x.feed_topic FROM question_bank_topic_table b JOIN subject_table x ON x.subject = b.bank_topic_name ORDER BY 2 LOOP
    FOR i IN 1..least(greatest(coalesce(p_each, 1), 0), 5) LOOP
      FOR k IN SELECT * FROM (VALUES ('climb', 'The climb', 10), ('blind', 'No peeking', 7)) x (style, name, size) LOOP
        CONTINUE WHEN (SELECT count(*) FROM feed_quiz_table f WHERE f.maker = v_owner AND f.subject = s.subject AND f.style = k.style AND f.locale = 'en') >= i;
        WITH free AS (
          SELECT d.bank_draft_id AS id, d.bank_draft_question AS q, d.bank_draft_options AS o, left(d.bank_draft_explanation, 240) AS e,
                 CASE d.bank_draft_difficulty WHEN 'easy' THEN 1 WHEN 'hard' THEN 3 ELSE 2 END AS hard
            FROM question_bank_draft_table d WHERE d.bank_topic_id = s.bank_topic_id AND d.bank_draft_published_question_id IS NOT NULL AND _feed_draft_free(d)
             AND char_length(d.bank_draft_question) <= 110 AND jsonb_array_length(d.bank_draft_options) BETWEEN 2 AND 4
             AND (SELECT max(char_length(x ->> 'text')) <= 40 AND count(*) FILTER (WHERE (x ->> 'correct')::boolean) = 1 FROM jsonb_array_elements(d.bank_draft_options) x)),
        ranked AS (SELECT f.*, row_number() OVER (PARTITION BY hard ORDER BY md5(id::text)) AS n FROM free f),
        -- A climb wants three easy, four middling and three hard ones; short of one kind, it takes the nearest.
        picked AS (SELECT * FROM ranked ORDER BY CASE WHEN k.style = 'climb' AND n <= CASE hard WHEN 2 THEN 4 ELSE 3 END THEN 0 ELSE 1 END, CASE WHEN k.style = 'climb' THEN -hard ELSE 0 END, n LIMIT k.size)
        SELECT array_agg(id), jsonb_agg(jsonb_build_object('body', q, 'note', e, 'options', (SELECT jsonb_agg(jsonb_build_object('body', x ->> 'text', 'correct', (x ->> 'correct')::boolean)) FROM jsonb_array_elements(o) x))
                 ORDER BY CASE WHEN k.style = 'climb' THEN hard ELSE 0 END, md5(id::text)) INTO v_ids, v_qs FROM picked;
        CONTINUE WHEN coalesce(cardinality(v_ids), 0) < k.size;
        v_title := left(s.subject || ': ' || lower(k.name), 76) || CASE WHEN i > 1 THEN ' ' || i ELSE '' END;
        v := _share_insert_quiz(v_owner, v_title, v_qs, _feed_seconds(k.style), NULL, 5);
        PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, s.feed_topic, s.feed_topic, s.feed_topic, 'en', NULL);
        UPDATE feed_quiz_table SET checked_at = now(), subject = s.subject, style = k.style WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
        UPDATE question_bank_draft_table SET bank_draft_feed = 'used' WHERE bank_draft_id = ANY (v_ids);
        v_made := v_made + 1;
      END LOOP;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'made', v_made);
END $function$

