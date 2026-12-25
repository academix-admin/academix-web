-- _launch_03_reminders: "Tonight's game starts in 15 minutes", outside the app (ACADEMIX_PLAN Part X, row 5).
-- Needs _launch_02. Sends nothing until the sender's address is set in platform_config_table ('push_sender_url')
-- and its secret in the vault ('push_sender_secret'); the notice still appears on the notifications page.
BEGIN;
CREATE TABLE IF NOT EXISTS public.push_device_table (
  push_device_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id    uuid NOT NULL REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('web', 'app')),
  address     text NOT NULL UNIQUE,                     -- the browser's push address, or the phone's token
  keys        jsonb NOT NULL DEFAULT '{}'::jsonb,       -- web: p256dh and auth, so only that browser can read it
  locale      text NOT NULL DEFAULT 'en',
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS push_device_table_user ON public.push_device_table (users_id);
CREATE TABLE IF NOT EXISTS public.reminder_table (
  users_id   uuid PRIMARY KEY REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  tonight    boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS reminder_table_tonight ON public.reminder_table (users_id) WHERE tonight;
ALTER TABLE public.scheduled_game_table ADD COLUMN IF NOT EXISTS reminded_at timestamptz;
ALTER TABLE public.push_device_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reminder_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_device_table, public.reminder_table FROM PUBLIC, anon, authenticated;

-- On: this device is remembered and the reminder set. Off: the reminder stops; this device is forgotten.
CREATE OR REPLACE FUNCTION public.reminder_set(p_on boolean, p_kind text DEFAULT NULL, p_address text DEFAULT NULL, p_keys jsonb DEFAULT NULL, p_locale text DEFAULT 'en')
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_me uuid := auth.uid();
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Reminder.sign_in', 'on', false); END IF;
  IF p_on AND p_address IS NOT NULL THEN
    IF length(p_address) > 1024 OR p_kind NOT IN ('web', 'app') OR (p_kind = 'web' AND p_address !~ '^https://') THEN
      RETURN jsonb_build_object('status', 'Reminder.bad_device', 'on', false);
    END IF;
    INSERT INTO push_device_table (users_id, kind, address, keys, locale)
    VALUES (v_me, p_kind, p_address, jsonb_build_object('p256dh', p_keys->>'p256dh', 'auth', p_keys->>'auth'), coalesce(left(p_locale, 5), 'en'))
    ON CONFLICT (address) DO UPDATE SET users_id = v_me, keys = excluded.keys, locale = excluded.locale, created_at = now();
    DELETE FROM push_device_table WHERE users_id = v_me AND push_device_id NOT IN   -- the ten newest devices
      (SELECT push_device_id FROM push_device_table WHERE users_id = v_me ORDER BY created_at DESC, push_device_id LIMIT 10);
  ELSIF NOT p_on AND p_address IS NOT NULL THEN
    DELETE FROM push_device_table WHERE users_id = v_me AND address = p_address;
  END IF;
  INSERT INTO reminder_table (users_id, tonight) VALUES (v_me, p_on)
  ON CONFLICT (users_id) DO UPDATE SET tonight = excluded.tonight, updated_at = now();
  RETURN jsonb_build_object('status', 'Reminder.ok', 'on', p_on);
END $f$;

CREATE OR REPLACE FUNCTION public.reminder_get()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object('status', 'Reminder.ok', 'on', coalesce((SELECT tonight FROM reminder_table WHERE users_id = auth.uid()), false),
    'app', coalesce((SELECT config_value = 'on' FROM platform_config_table WHERE config_key = 'push_app'), false))
$f$;

-- Signing out on a shared phone: this device stops getting this account's notices.
CREATE OR REPLACE FUNCTION public.push_device_forget(p_address text)
 RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  DELETE FROM push_device_table WHERE address = p_address AND users_id = auth.uid()
$f$;

-- Once per game, 15 minutes before: a notice for everyone who asked and everyone already in, then the pushes,
-- 100 devices to a call. The row is stamped first, so two runs can never send twice.
CREATE OR REPLACE FUNCTION public.send_tonight_reminders()
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

-- The sender says which addresses no longer exist.
CREATE OR REPLACE FUNCTION public.push_devices_gone(p_addresses text[])
 RETURNS int LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH d AS (DELETE FROM push_device_table WHERE address = ANY (p_addresses) RETURNING 1) SELECT count(*)::int FROM d
$f$;

REVOKE ALL ON FUNCTION public.reminder_set(boolean, text, text, jsonb, text), public.reminder_get(), public.push_device_forget(text), public.send_tonight_reminders(), public.push_devices_gone(text[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reminder_set(boolean, text, text, jsonb, text), public.reminder_get(), public.push_device_forget(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.send_tonight_reminders(), public.push_devices_gone(text[]) TO service_role;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES ('push_sender_url', '', 'The push-sender function (academix-platform). Empty: no pushes.'),
  ('push_app', 'off', 'on: the app offers the 8pm reminder. Only after the sender holds the Firebase key and a push reached a real phone.') ON CONFLICT (config_key) DO NOTHING;
-- Every five minutes, one indexed look at one small table: the game's hour can change without touching this.
SELECT cron.schedule('tonight-reminders', '*/5 * * * *', 'SELECT public.send_tonight_reminders()');
COMMIT;
