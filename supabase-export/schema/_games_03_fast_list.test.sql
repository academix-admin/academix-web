-- Player 1 may play the seed's one topic: 12 paid questions, a game needs 10.
SET LOCAL session_replication_role = replica;
UPDATE subject_table SET topics_id = '00000000-0000-0000-0000-0000000000f1' WHERE subject = 'Nigerian History before 1900';
CREATE FUNCTION pg_temp.list(p text DEFAULT NULL) RETURNS int LANGUAGE sql AS $$ SELECT count(*)::int FROM fetch_available_quizzes('en', 'public', 20, '{}', p) $$;
CREATE FUNCTION pg_temp.n(p_most int DEFAULT NULL) RETURNS int LANGUAGE sql AS $$ SELECT count_accepted_questions(pg_temp.u(1), '00000000-0000-0000-0000-0000000000f1', 'en', 'ng', '31', 'm', p_most => p_most) $$;
DO $t$
BEGIN
  PERFORM pg_temp.as_user(1);
  ASSERT pg_temp.n() = 12 AND pg_temp.n(10) = 10 AND pg_temp.n(50) = 12, 'all of them, or as many as asked for: ' || pg_temp.n() || ', ' || pg_temp.n(10);
  ASSERT (SELECT count(*) FROM get_accepted_questions(pg_temp.u(1), '00000000-0000-0000-0000-0000000000f1', 'en', 'ng', '31', 'm')) = 12, 'the six-word call still works';
  ASSERT pg_temp.list() = 1, 'the topic is listed: ' || pg_temp.list();
  ASSERT pg_temp.list('histor') = 1 AND pg_temp.list('Benin kingdom') = 1 AND pg_temp.list('nigerian histry') = 1 AND pg_temp.list('zzzz') = 0, 'found by part of its name, by everyday words, nearly spelled, and not by nonsense: ' || concat_ws(', ', pg_temp.list('histor'), pg_temp.list('Benin kingdom'), pg_temp.list('nigerian histry'), pg_temp.list('zzzz'));
  UPDATE questions_table SET questions_suspended_at = now() WHERE questions_id IN (SELECT questions_id FROM questions_table WHERE topics_id = '00000000-0000-0000-0000-0000000000f1' ORDER BY 1 LIMIT 3);
  ASSERT pg_temp.n() = 9 AND pg_temp.list() = 0, 'nine are not a game';
  ASSERT NOT has_function_privilege('anon', 'find_topics(text)', 'execute') AND has_function_privilege('authenticated', 'find_topics(text)', 'execute') AND (SELECT count(*) FROM pg_proc WHERE proname IN ('get_accepted_questions', 'count_accepted_questions')) = 2, 'one of each, and who may call';
END $t$;
