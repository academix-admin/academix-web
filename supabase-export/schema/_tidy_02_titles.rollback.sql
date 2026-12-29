-- Undo of _tidy_02_titles. The whole titles stay: the cut ones were wrong.
BEGIN;
CREATE OR REPLACE FUNCTION public._feed_fill(p_each integer DEFAULT 8)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_owner uuid := (SELECT official FROM feed_setting_table); s record; g record; v jsonb; v_made int := 0; v_here int; v_n int; v_title text;
BEGIN
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  FOR s IN SELECT b.bank_topic_id, x.subject, x.feed_topic FROM question_bank_topic_table b JOIN subject_table x ON x.subject = b.bank_topic_name ORDER BY 2 LOOP
    SELECT count(*) INTO v_here FROM feed_quiz_table f WHERE f.maker = v_owner AND f.subject = s.subject AND f.locale = 'en';
    FOR g IN
      WITH free AS (
        SELECT d.bank_draft_id AS id, d.bank_draft_question AS q, d.bank_draft_options AS o, left(d.bank_draft_explanation, 240) AS e, coalesce(nullif(btrim(d.bank_draft_subtopic), ''), s.subject) AS part
          FROM question_bank_draft_table d WHERE d.bank_topic_id = s.bank_topic_id AND d.bank_draft_published_question_id IS NOT NULL AND _feed_draft_free(d)
           AND char_length(d.bank_draft_question) <= 110 AND jsonb_array_length(d.bank_draft_options) BETWEEN 2 AND 4
           AND (SELECT max(char_length(x ->> 'text')) <= 40 AND count(*) FILTER (WHERE (x ->> 'correct')::boolean) = 1 FROM jsonb_array_elements(d.bank_draft_options) x)),
      sized AS (SELECT f.*, count(*) OVER (PARTITION BY part) >= 5 AS own FROM free f),   -- a part with too few joins the subject's mixed ones
      placed AS (SELECT z.*, CASE WHEN own THEN part ELSE s.subject END AS name, (row_number() OVER (PARTITION BY CASE WHEN own THEN part ELSE s.subject END ORDER BY md5(id::text)) - 1) / 5 AS set FROM sized z)
      SELECT name, set, array_agg(id) AS ids, jsonb_agg(jsonb_build_object('body', q, 'note', e, 'options', (SELECT jsonb_agg(jsonb_build_object('body', x ->> 'text', 'correct', (x ->> 'correct')::boolean)) FROM jsonb_array_elements(o) x)) ORDER BY md5(id::text)) AS qs
        FROM placed GROUP BY name, set HAVING count(*) = 5 ORDER BY set, name LIMIT greatest(0, p_each - v_here)
    LOOP
      v_title := left(CASE WHEN g.name = s.subject THEN s.subject ELSE s.subject || ': ' || g.name END, 72);
      SELECT count(*) + 1 INTO v_n FROM feed_quiz_table f JOIN share_quiz_table q USING (share_quiz_id) WHERE f.maker = v_owner AND (q.share_quiz_title = v_title OR q.share_quiz_title LIKE replace(replace(v_title, '%', ''), '_', '') || ' %');
      v := _share_insert_quiz(v_owner, v_title || CASE WHEN v_n > 1 OR g.name = s.subject THEN ' ' || v_n ELSE '' END, g.qs, 20, NULL, 5);
      PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, s.feed_topic, s.feed_topic, s.feed_topic, 'en', NULL);
      UPDATE feed_quiz_table SET checked_at = now(), subject = s.subject WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
      UPDATE question_bank_draft_table SET bank_draft_feed = 'used' WHERE bank_draft_id = ANY (g.ids);
      v_made := v_made + 1;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'made', v_made);
END $function$;
DROP FUNCTION IF EXISTS public._feed_title(text, text);
REVOKE EXECUTE ON FUNCTION public.get_category_exists(text, uuid, boolean, text), public.get_topic_exists(text, uuid, uuid, boolean, text) FROM authenticated;
COMMIT;
