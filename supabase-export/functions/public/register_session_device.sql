-- schema:   public
-- function: register_session_device(p_device_name text, p_platform text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.register_session_device(p_device_name text, p_platform text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public', 'extensions', 'net'
AS $function$
DECLARE
  v_sid    uuid := nullif(current_setting('request.jwt.claims', true)::json ->> 'session_id','')::uuid;
  v_uid    uuid := auth.uid();
  v_name   text := nullif(btrim(p_device_name),'');
  v_plat   text := nullif(btrim(p_platform),'');
  v_new    boolean;
  v_known  boolean;
  v_ip     text;
  v_ua     text;
  v_created timestamptz;
BEGIN
  IF v_sid IS NULL OR v_uid IS NULL THEN RETURN; END IF;

  INSERT INTO public.session_devices(session_id, user_id, device_name, platform, created_at, updated_at)
    VALUES (v_sid, v_uid, v_name, v_plat, now(), now())
  ON CONFLICT (session_id) DO UPDATE
    SET device_name = COALESCE(EXCLUDED.device_name, public.session_devices.device_name),
        platform    = COALESCE(EXCLUDED.platform,    public.session_devices.platform),
        updated_at  = now()
  RETURNING (xmax = 0) INTO v_new;

  IF v_new THEN
    SELECT EXISTS(
      SELECT 1 FROM public.session_devices d
      WHERE d.user_id = v_uid
        AND d.session_id <> v_sid
        AND d.device_name IS NOT DISTINCT FROM v_name
        AND d.platform    IS NOT DISTINCT FROM v_plat
    ) INTO v_known;

    SELECT host(s.ip)::text, s.user_agent, s.created_at
      INTO v_ip, v_ua, v_created
      FROM auth.sessions s WHERE s.id = v_sid;

    PERFORM net.http_post(
      url := 'https://alvrcmblmuxsthzodxwsif6vju0koxgu.lambda-url.eu-north-1.on.aws/',
      headers := jsonb_build_object('Content-Type','application/json'),
      body := jsonb_build_object(
        'secret',        public.notify_secret(),
        'event',         'session_device',
        'user_id',       v_uid,
        'session_id',    v_sid,
        'ip',            v_ip,
        'user_agent',    v_ua,
        'created_at',    v_created,
        'device_name',   v_name,
        'platform',      v_plat,
        'is_known_device', v_known
      )
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  RETURN;
END;
$function$

