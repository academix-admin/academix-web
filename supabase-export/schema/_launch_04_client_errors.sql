-- _launch_04_client_errors: what broke on people's screens (ACADEMIX_PLAN Part X, row 9).
-- One row per different failure per day with a count, so a loop on one phone cannot fill the table.
-- No account, email or address is stored: how many people it reached is a count of one-way marks.
BEGIN;
CREATE TABLE IF NOT EXISTS public.client_error_table (
  error_day    date NOT NULL DEFAULT (now() AT TIME ZONE 'Africa/Lagos')::date,
  app          text NOT NULL CHECK (app IN ('web', 'android', 'ios')),
  fingerprint  text NOT NULL,
  app_version  text NOT NULL DEFAULT '',
  place        text NOT NULL DEFAULT '',
  message      text NOT NULL,
  stack        text NOT NULL DEFAULT '',
  device       text NOT NULL DEFAULT '',
  times        int NOT NULL DEFAULT 1,
  people       text[] NOT NULL DEFAULT '{}',
  first_at     timestamptz NOT NULL DEFAULT now(),
  last_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (error_day, app, fingerprint)
);
ALTER TABLE public.client_error_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.client_error_table FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.report_client_error(p_app text, p_version text, p_place text, p_message text, p_stack text DEFAULT '', p_device text DEFAULT '')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE
  v_day date := (now() AT TIME ZONE 'Africa/Lagos')::date;
  -- Emails, long numbers and tokens are blanked before anything is kept.
  v_msg text := left(regexp_replace(regexp_replace(coalesce(p_message, ''), '[^\s@]+@[^\s@]+', '[email]', 'g'), '[0-9]{6,}|[A-Za-z0-9_-]{40,}', '[...]', 'g'), 500);
  v_stack text := left(regexp_replace(regexp_replace(coalesce(p_stack, ''), '[^\s@]+@[^\s@]+\.[a-z]{2,}', '[email]', 'g'), 'eyJ[A-Za-z0-9_.-]+', '[token]', 'g'), 4000);
  v_print text; v_who text;
BEGIN
  IF p_app NOT IN ('web', 'android', 'ios') OR v_msg = '' THEN RETURN; END IF;
  v_print := md5(v_msg || '|' || left(coalesce(p_place, ''), 200) || '|' || split_part(v_stack, E'\n', 2));
  v_who := left(md5(v_day || coalesce(auth.uid()::text, coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-'))), 12);
  UPDATE client_error_table SET times = times + 1, last_at = now(), app_version = left(coalesce(p_version, ''), 40),
         people = CASE WHEN v_who = ANY (people) OR cardinality(people) >= 500 THEN people ELSE people || v_who END
   WHERE error_day = v_day AND app = p_app AND fingerprint = v_print AND times < 100000;
  IF FOUND OR (SELECT count(*) FROM client_error_table WHERE error_day = v_day AND app = p_app) >= 500 THEN RETURN; END IF;
  INSERT INTO client_error_table (error_day, app, fingerprint, app_version, place, message, stack, device, people)
  VALUES (v_day, p_app, v_print, left(coalesce(p_version, ''), 40), left(coalesce(p_place, ''), 200), v_msg, v_stack, left(coalesce(p_device, ''), 200), ARRAY[v_who])
  ON CONFLICT (error_day, app, fingerprint) DO UPDATE SET times = client_error_table.times + 1, last_at = now();
END $f$;
REVOKE ALL ON FUNCTION public.report_client_error(text, text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_client_error(text, text, text, text, text, text) TO anon, authenticated, service_role;
SELECT cron.schedule('client-error-cleanup', '25 3 * * *', $c$DELETE FROM public.client_error_table WHERE error_day < current_date - 60$c$);
COMMIT;
