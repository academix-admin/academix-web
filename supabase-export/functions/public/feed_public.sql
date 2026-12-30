-- schema:   public
-- function: feed_public(p_locale text, p_page integer, p_about text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_public(p_locale text DEFAULT 'en'::text, p_page integer DEFAULT 0, p_about text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- Checked quizzes, and people's own once 30 have seen them and nobody reported them. Subjects take turns. Each quiz comes round again
-- with its next question, and the day decides which question it starts on. [_search_02] p_about: one subject only, for what this phone likes.
DECLARE v_l text := lower(left(coalesce(p_locale, 'en'), 2)); v_nobody uuid := '00000000-0000-0000-0000-000000000000';
        v_page int := least(greatest(coalesce(p_page, 0), 0), 49); v_ids uuid[]; v_n int; v_day int := (extract(epoch FROM now()) / 86400)::int; v_cards jsonb;
BEGIN
  IF (SELECT count(*) FROM (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL LIMIT 20) x) < 20 OR p_about IS NOT NULL AND NOT EXISTS (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL AND subject = p_about) THEN v_l := 'en'; END IF;
  -- [_feed_03] Every kind of quiz in turn: of ten cards about five are quick, two climb, two are no peeking, one is true or false.
  SELECT array_agg(share_quiz_id ORDER BY nth * CASE style WHEN 'quick' THEN 2 WHEN 'fire' THEN 10 ELSE 5 END, style, share_quiz_id) INTO v_ids FROM (
   SELECT y.*, row_number() OVER (PARTITION BY style ORDER BY turn, score DESC, share_quiz_id) AS nth FROM (
    SELECT x.*, row_number() OVER (PARTITION BY style, coalesce(subject, feed_topic) ORDER BY score DESC, share_quiz_id) AS turn FROM (
      SELECT f.share_quiz_id, f.feed_topic, f.subject, f.style, f.quality + 1.5 * exp(-extract(epoch FROM date_trunc('hour', now()) - f.published_at) / 604800.0) + (abs(hashtext(f.share_quiz_id::text || v_day)) % 100) / 60.0 AS score
        FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id)
       WHERE (p_about IS NULL OR f.subject = p_about) AND f.locale = v_l AND f.hidden_at IS NULL AND s.share_quiz_status = 'open'
         AND (f.checked_at IS NOT NULL OR (f.shows >= 30 AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.share_quiz_id = f.share_quiz_id AND m.kind = 'report')))
       ORDER BY f.quality DESC LIMIT 400) x) y) z;
  v_n := coalesce(cardinality(v_ids), 0);
  IF v_n = 0 THEN RETURN '{"status": "Feed.ok", "cards": [], "more": false}'; END IF;
  SELECT coalesce(jsonb_agg(_feed_public_card(v_ids[(i % v_n) + 1], i / v_n, v_day, p_locale) ORDER BY i), '[]') INTO v_cards
    FROM generate_series(v_page * 20, v_page * 20 + 19) i WHERE i / v_n < 5;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', (SELECT coalesce(jsonb_agg(c), '[]') FROM jsonb_array_elements(v_cards) c WHERE c <> 'null'), 'more', (v_page * 20 + 20) / v_n < 5);
END $function$

