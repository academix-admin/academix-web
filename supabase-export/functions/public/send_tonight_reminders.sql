-- schema:   public
-- function: send_tonight_reminders()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.send_tonight_reminders()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE g record; v_url text; v_secret text; v_people int := 0; v_calls int := 0; r record;
BEGIN
  UPDATE scheduled_game_table SET reminded_at = now()
   WHERE game_date = (SELECT game_date FROM scheduled_game_table WHERE reminded_at IS NULL AND pools_id IS NOT NULL
                        AND starts_at BETWEEN now() + INTERVAL '2 minutes' AND now() + INTERVAL '16 minutes'
                      ORDER BY starts_at LIMIT 1 FOR UPDATE SKIP LOCKED)
  RETURNING * INTO g;
  IF g IS NULL THEN RETURN jsonb_build_object('status', 'Reminder.none'); END IF;
  WITH joined AS (SELECT DISTINCT m.users_id FROM scheduled_game_pool_table sp JOIN pools_members_table m ON m.pools_id = sp.pools_id WHERE sp.game_date = g.game_date),
       who AS (SELECT users_id, true AS is_in FROM joined UNION ALL SELECT a.users_id, false FROM reminder_table a WHERE a.tonight AND NOT EXISTS (SELECT 1 FROM joined j WHERE j.users_id = a.users_id))
  INSERT INTO notification_table (users_id, kind, once_key, facts)
  SELECT w.users_id, 'tonight', 'tonight:' || g.game_date, jsonb_build_object('topic', t.topics_identity, 'topics_id', g.topics_id, 'starts_at', g.starts_at, 'price', c.challenge_price, 'joined', w.is_in)
    FROM who w JOIN topics_table t ON t.topics_id = g.topics_id JOIN challenge_table c ON c.challenge_id = g.challenge_id
  ON CONFLICT (users_id, once_key) DO NOTHING;
  GET DIAGNOSTICS v_people = ROW_COUNT;

  v_url := nullif((SELECT config_value FROM platform_config_table WHERE config_key = 'push_sender_url'), '');
  v_secret := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'push_sender_secret' LIMIT 1);
  IF v_url IS NOT NULL AND v_secret IS NOT NULL THEN
    FOR r IN SELECT jsonb_agg(x.m) AS batch FROM (
        SELECT jsonb_build_object('kind', d.kind, 'address', d.address, 'keys', d.keys, 'locale', d.locale, 'notice', 'tonight',
                 'facts', n.facts || jsonb_build_object('topic', (SELECT translation FROM translate(n.facts->'topic', d.locale)))) AS m,
               (row_number() OVER (ORDER BY d.push_device_id) - 1) / 100 AS part
          FROM notification_table n JOIN push_device_table d ON d.users_id = n.users_id
         WHERE n.once_key = 'tonight:' || g.game_date) x GROUP BY x.part
    LOOP
      PERFORM net.http_post(url := v_url, headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secret),
                            body := jsonb_build_object('messages', r.batch), timeout_milliseconds := 20000);
      v_calls := v_calls + 1;
    END LOOP;
  END IF;
  RETURN jsonb_build_object('status', 'Reminder.sent', 'people', v_people, 'calls', v_calls);
END $function$

