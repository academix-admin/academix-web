-- schema:   public
-- function: reminder_set(p_on boolean, p_kind text, p_address text, p_keys jsonb, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reminder_set(p_on boolean, p_kind text DEFAULT NULL::text, p_address text DEFAULT NULL::text, p_keys jsonb DEFAULT NULL::jsonb, p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
END $function$

