-- _tidy_02_titles: two corrections to what went live on 30 Dec. Needs _search_02_subjects and _tidy_01_testers.
--   1. An official quiz's title was cut at 72 letters, in the middle of a word ("Constitutional Amendments in Niger").
--      A long one now keeps its part alone, whole. The quizzes already made are renamed the same way.
--   2. _tidy_01 let the "is this name taken" checks read as the owner, but nobody signed in may call them. The two the pages use are opened.
BEGIN;

CREATE OR REPLACE FUNCTION public._feed_title(p_subject text, p_part text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public' AS $f$
  SELECT CASE WHEN p_part = p_subject THEN p_subject
              WHEN char_length(p_subject || ': ' || p_part) <= 72 THEN p_subject || ': ' || p_part
              WHEN char_length(p_part) <= 72 THEN upper(left(p_part, 1)) || substr(p_part, 2)
              ELSE regexp_replace(left(p_part, 72), '\s+\S*$', '') END $f$;
REVOKE ALL ON FUNCTION public._feed_title(text, text) FROM PUBLIC, anon, authenticated;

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
      v_title := _feed_title(s.subject, g.name);
      SELECT count(*) + 1 INTO v_n FROM feed_quiz_table f JOIN share_quiz_table q USING (share_quiz_id) WHERE f.maker = v_owner AND (q.share_quiz_title = v_title OR q.share_quiz_title LIKE replace(replace(v_title, '%', ''), '_', '') || ' %');
      v := _share_insert_quiz(v_owner, v_title || CASE WHEN v_n > 1 OR g.name = s.subject THEN ' ' || v_n ELSE '' END, g.qs, 20, NULL, 5);
      PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, s.feed_topic, s.feed_topic, s.feed_topic, 'en', NULL);
      UPDATE feed_search_table SET search_text = left(_feed_plain(s.subject) || ' ' || search_text, 4000) WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;   -- a title may leave the subject out
      UPDATE feed_quiz_table SET checked_at = now(), subject = s.subject WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
      UPDATE question_bank_draft_table SET bank_draft_feed = 'used' WHERE bank_draft_id = ANY (g.ids);
      v_made := v_made + 1;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'made', v_made);
END $function$;

-- The ones already made: a title cut at 72, whose part is known from the questions of its subject.
WITH parts AS (
  SELECT DISTINCT x.subject, btrim(d.bank_draft_subtopic) AS part FROM question_bank_draft_table d JOIN question_bank_topic_table b USING (bank_topic_id) JOIN subject_table x ON x.subject = b.bank_topic_name
   WHERE d.bank_draft_feed = 'used' AND char_length(x.subject || ': ' || btrim(d.bank_draft_subtopic)) > 72
), named AS (
  SELECT q.share_quiz_id, min(_feed_title(p.subject, p.part)) || substr(q.share_quiz_title, 73) AS title
    FROM feed_quiz_table f JOIN share_quiz_table q USING (share_quiz_id) JOIN parts p ON p.subject = f.subject AND left(p.subject || ': ' || p.part, 72) = left(q.share_quiz_title, 72)
   WHERE f.maker = (SELECT official FROM feed_setting_table)
   GROUP BY q.share_quiz_id, q.share_quiz_title HAVING count(*) = 1
), renamed AS (
  UPDATE share_quiz_table q SET share_quiz_title = n.title FROM named n WHERE q.share_quiz_id = n.share_quiz_id RETURNING q.share_quiz_id, n.title
)
UPDATE feed_search_table s SET search_text = left(_feed_plain(r.title) || ' ' || s.search_text, 4000) FROM renamed r WHERE s.share_quiz_id = r.share_quiz_id;

REVOKE ALL ON FUNCTION public.get_category_exists(text, uuid, boolean, text), public.get_topic_exists(text, uuid, uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_category_exists(text, uuid, boolean, text), public.get_topic_exists(text, uuid, uuid, boolean, text) TO authenticated;

COMMIT;
