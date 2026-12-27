DO $t$
DECLARE me uuid := (SELECT users_id FROM users_table ORDER BY users_id LIMIT 1); other uuid := (SELECT users_id FROM users_table ORDER BY users_id DESC LIMIT 1);
BEGIN
  ASSERT me <> other, 'two people to test with';
  FOR i IN 1..5 LOOP ASSERT take_statement_turn(me), 'turn ' || i; END LOOP;
  ASSERT NOT take_statement_turn(me), 'the sixth in an hour waits';
  ASSERT take_statement_turn(other), 'someone else does not';
  FOR h IN 1..3 LOOP
    UPDATE statement_turn_table SET asked_at = asked_at - interval '2 hours' WHERE users_id = me;
    FOR i IN 1..5 LOOP ASSERT take_statement_turn(me), 'hour ' || h || ', turn ' || i; END LOOP;
  END LOOP;
  UPDATE statement_turn_table SET asked_at = asked_at - interval '2 hours' WHERE users_id = me;
  ASSERT NOT take_statement_turn(me), 'twenty in a day is all';
  UPDATE statement_turn_table SET asked_at = asked_at - interval '1 day' WHERE users_id = me;
  ASSERT take_statement_turn(me), 'and the next day starts again';
  ASSERT (SELECT count(*) FROM statement_turn_table WHERE users_id = me) = 1, 'old ones are not kept';
  ASSERT NOT has_function_privilege('authenticated', 'public.take_statement_turn(uuid)', 'EXECUTE') AND NOT has_function_privilege('anon', 'public.take_statement_turn(uuid)', 'EXECUTE'), 'the service only';
  ASSERT NOT has_table_privilege('authenticated', 'public.statement_turn_table', 'SELECT') AND NOT has_table_privilege('anon', 'public.statement_turn_table', 'INSERT'), 'the list is closed';
END $t$;
