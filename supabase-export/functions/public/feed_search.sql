-- schema:   public
-- function: feed_search(p_locale text, p_text text, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_search(p_locale text DEFAULT 'en'::text, p_text text DEFAULT ''::text, p_limit integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_uid uuid := _share_account(); v_state text := _feed_state(); v_locale text := lower(left(coalesce(p_locale, 'en'), 2));
  v_limit int := greatest(1, least(coalesce(p_limit, 12), 30)); v_words text[]; v_any boolean; v_quizzes jsonb; v_people jsonb; v_about text[]; v_topics jsonb;
BEGIN
  v_words := ARRAY(SELECT DISTINCT w FROM unnest(string_to_array(_feed_plain(left(p_text, 80)), ' ')) w
                    WHERE length(w) > 1 AND w NOT IN ('the', 'of', 'in', 'is', 'for', 'and', 'about', 'quiz', 'le', 'la', 'les', 'de', 'des', 'du', 'et', 'sur') LIMIT 6);
  IF cardinality(v_words) = 0 THEN
    WITH hot AS (SELECT m.share_quiz_id, sum(CASE WHEN m.state_code = v_state THEN 3 ELSE 1 END) AS n, bool_or(m.state_code = v_state) AS here
                   FROM feed_mark_table m WHERE m.kind IN ('like', 'share', 'play') AND m.created_at > now() - interval '3 days' GROUP BY 1 ORDER BY 2 DESC LIMIT 100)
    SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, v_locale) ORDER BY x.o DESC), '[]'), coalesce(bool_or(x.here), false) INTO v_quizzes, v_any
      FROM (SELECT f.share_quiz_id, coalesce(h.n, 0) * 100 + f.quality AS o, h.here FROM feed_quiz_table f LEFT JOIN hot h USING (share_quiz_id)
             WHERE f.hidden_at IS NULL AND f.locale = v_locale ORDER BY 2 DESC LIMIT v_limit) x;
    RETURN jsonb_build_object('status', 'Feed.ok', 'rising', true, 'state', CASE WHEN v_any THEN v_state END, 'quizzes', v_quizzes, 'people', '[]'::jsonb, 'topics', '[]'::jsonb);
  END IF;
  -- [_search_02] a short word must be nearly right: at half, "math" was "match" and brought football.
  PERFORM set_config('pg_trgm.word_similarity_threshold', CASE WHEN (SELECT min(length(w)) FROM unnest(v_words) w) <= 5 THEN '0.65' ELSE '0.5' END, true);
  -- [_search_02] the subjects the words mean: "accountant", "acounting" and "ICAN" are all Financial Accounting.
  SELECT array_agg(s.subject ORDER BY s.score DESC), coalesce(jsonb_agg(jsonb_build_object('id', t.topics_id, 'name', t.topics_identity, 'image', t.topics_image) ORDER BY s.score DESC) FILTER (WHERE t.topics_id IS NOT NULL), '[]')
    INTO v_about, v_topics FROM _find_subjects(p_text) s LEFT JOIN LATERAL (SELECT x.topics_id, (SELECT translation FROM translate(x.topics_identity, v_locale)) AS topics_identity, x.topics_image
      FROM topics_table x WHERE x.topics_id = s.topics_id AND x.topics_visible AND EXISTS (SELECT 1 FROM questions_table q WHERE q.topics_id = x.topics_id AND q.questions_bank = 'practice' AND q.questions_visible AND q.questions_pulled_at IS NULL)) t ON true;
  -- Every word must be somewhere in it, nearly spelled is enough; a hit in the title counts most, then the topic.
  SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, v_locale) ORDER BY x.o DESC), '[]') INTO v_quizzes
    FROM (SELECT f.share_quiz_id, f.quality * 0.15 + CASE WHEN f.locale = v_locale THEN 0.5 ELSE 0 END + (SELECT sum(
                 3 * word_similarity(w, _feed_plain(s.share_quiz_title)) + 1.5 * word_similarity(w, _feed_plain((t.names ->> 'en') || ' ' || (t.names ->> 'fr'))) + word_similarity(w, f.search_text)) FROM unnest(v_words) w) + CASE WHEN f.subject = ANY (v_about) THEN 4 - 0.5 * array_position(v_about, f.subject) ELSE 0 END AS o
            FROM (SELECT * FROM (SELECT q.*, d.search_text FROM feed_search_table d JOIN feed_quiz_table q USING (share_quiz_id)   -- the best few hundred matches are scored closely
                   WHERE q.hidden_at IS NULL AND v_words[1] <% d.search_text AND NOT EXISTS (SELECT 1 FROM unnest(v_words) w WHERE NOT (w <% d.search_text))
                   ORDER BY q.quality DESC LIMIT 200) y
                  UNION SELECT q.*, d.search_text FROM feed_quiz_table q JOIN feed_search_table d USING (share_quiz_id) WHERE q.hidden_at IS NULL AND q.locale = v_locale AND q.subject = ANY (v_about[1:4])) f JOIN share_quiz_table s USING (share_quiz_id) JOIN feed_topic_table t ON t.feed_topic = f.feed_topic
           WHERE s.share_quiz_status = 'open' ORDER BY o DESC LIMIT v_limit) x;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.users_id, 'username', x.users_username, 'name', x.users_names, 'image', x.users_image, 'quizzes', x.n, 'seal', _seal(x.users_id),
           'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = v_uid AND w.users_creator_id = x.users_id)) ORDER BY x.o DESC, x.n DESC), '[]') INTO v_people
    FROM (SELECT u.users_id, u.users_username, u.users_names, u.users_image, m.n, (SELECT min(word_similarity(w, _feed_plain(u.users_names || ' ' || u.users_username))) FROM unnest(v_words) w) AS o
            FROM (SELECT maker, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) m JOIN users_table u ON u.users_id = m.maker WHERE u.users_id <> v_uid ORDER BY o DESC LIMIT 5) x
   WHERE x.o >= 0.6;
  RETURN jsonb_build_object('status', 'Feed.ok', 'rising', false, 'quizzes', v_quizzes, 'people', v_people, 'topics', v_topics);
END $function$

