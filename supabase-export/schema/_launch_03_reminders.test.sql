SELECT pg_temp.as_user(1);
DO $t$
DECLARE r jsonb; b jsonb;
BEGIN
  ASSERT (reminder_get()->>'on')::boolean IS FALSE, 'off to begin with';
  r := reminder_set(true, 'web', 'http://not-secure', '{}'); ASSERT r->>'status' = 'Reminder.bad_device', 'only https addresses';
  r := reminder_set(true, 'web', 'https://push.example/1', '{"p256dh":"k","auth":"a"}', 'fr'); ASSERT (r->>'on')::boolean, 'on';
  PERFORM pg_temp.as_user(3); PERFORM reminder_set(false, 'web', NULL, NULL);
  SET LOCAL session_replication_role = replica;
  INSERT INTO pools_members_table (users_id, pools_id) VALUES (pg_temp.u(2), '00000000-0000-0000-0000-0000000000b1');
  SET LOCAL session_replication_role = origin;
  -- no sender set: notices only
  BEGIN
    r := send_tonight_reminders();
    ASSERT (r->>'people')::int = 2 AND (r->>'calls')::int = 0, 'who asked and who is in, nobody else: ' || r::text;
    ASSERT (SELECT facts->>'joined' FROM notification_table WHERE users_id = pg_temp.u(2) AND kind = 'tonight') = 'true', 'a player already in is told theirs starts';
    ASSERT send_tonight_reminders()->>'status' = 'Reminder.none', 'never twice';
  END;
  UPDATE scheduled_game_table SET reminded_at = NULL; DELETE FROM notification_table;
  UPDATE platform_config_table SET config_value = 'https://sender.example' WHERE config_key = 'push_sender_url';
  INSERT INTO vault.decrypted_secrets VALUES ('push_sender_secret', 's');
  r := send_tonight_reminders(); ASSERT (r->>'calls')::int = 1, 'one call: ' || r::text;
  SELECT body INTO b FROM net.sent ORDER BY id DESC LIMIT 1;
  ASSERT b->'messages'->0->'facts'->>'topic' = 'Histoire du Nigeria' AND b->'messages'->0->'keys'->>'auth' = 'a', 'in that device''s language, with its keys: ' || b::text;
  ASSERT push_devices_gone(ARRAY['https://push.example/1']) = 1, 'a dead address is forgotten';
  UPDATE scheduled_game_table SET reminded_at = NULL, starts_at = now() + interval '3 hours';
  ASSERT send_tonight_reminders()->>'status' = 'Reminder.none', 'not three hours early';
  ASSERT NOT has_function_privilege('authenticated', 'public.send_tonight_reminders()', 'EXECUTE') AND NOT has_function_privilege('authenticated', 'public.push_devices_gone(text[])', 'EXECUTE'), 'only the server sends';
END $t$;
