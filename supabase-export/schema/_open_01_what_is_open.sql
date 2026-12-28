-- _open_01_what_is_open: what is open for the person asking (ACADEMIX_PLAN XII.5, the free test launch). The switches in features_table already
-- refuse a game, a top up or a withdrawal; this says so before anybody taps, so the website and the app offer only what works, country by
-- country. While paid games are shut, an adult can ask to be told when they open.
-- Changes no switch. Rollback: _open_01_what_is_open.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE TABLE IF NOT EXISTS public.open_wait_table (
  users_id   uuid PRIMARY KEY REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  told_at    timestamptz                                   -- when we told them
);
ALTER TABLE public.open_wait_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.open_wait_table FROM PUBLIC, anon, authenticated;

ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset', 'team_answer', 'desk_waiting', 'games_open'));

-- The same questions as get_feature_status, for one person and one country. A country we cannot tell passes: the service itself decides then.
CREATE OR REPLACE FUNCTION public._open_here(p_feature text, p_user uuid, p_country text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT coalesce((SELECT ft.features_active
      AND (p_country IS NULL OR coalesce((SELECT value FROM decontrol(ft.country_control, p_country, 'en', ARRAY['default']::text[], true)), false))
      AND (u.age IS NULL OR coalesce((SELECT value FROM decontrol(ft.age_control, u.age, 'en', ARRAY['default']::text[], true)), false))
      AND (u.sex IS NULL OR coalesce((SELECT value FROM decontrol(ft.gender_control, u.sex, 'en', ARRAY['default']::text[], true)), false))
    FROM features_table ft
    LEFT JOIN (SELECT _user_age(users_id)::text AS age, CASE WHEN users_sex = 'Gender.male' THEN 'm' ELSE 'f' END AS sex FROM users_table WHERE users_id = p_user) u ON true
   WHERE ft.features_checker = p_feature LIMIT 1), false)
$f$;

-- games: joining a game with an entry; add: top up; out: withdraw. tell: may ask to be told (18 and over, with an account); told: has asked.
-- p_country: the web server asks once for everybody not signed in.
CREATE OR REPLACE FUNCTION public.what_is_open(p_country text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_me uuid := CASE WHEN is_guest() THEN NULL ELSE auth.uid() END; v_country text;
BEGIN
  v_country := lower(coalesce(nullif(left(p_country, 2), ''), nullif(nullif(current_setting('request.headers', true), '')::jsonb ->> 'cf-ipcountry', 'XX'),
    (SELECT c.country_two_iso_code FROM users_table u JOIN country_table c USING (country_id) WHERE u.users_id = v_me)));
  RETURN jsonb_build_object('games', _open_here('Features.quiz_taking', v_me, v_country), 'add', _open_here('Features.top_up', v_me, v_country), 'out', _open_here('Features.withdraw', v_me, v_country),
    'tell', v_me IS NOT NULL AND _share_is_adult(v_me), 'told', EXISTS (SELECT 1 FROM open_wait_table WHERE users_id = v_me AND told_at IS NULL));
END $f$;

CREATE OR REPLACE FUNCTION public.open_tell_me(p_on boolean DEFAULT true)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_me uuid := auth.uid();
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Open.sign_in'); END IF;
  IF NOT _share_is_adult(v_me) THEN RETURN jsonb_build_object('status', 'Open.adults'); END IF;
  IF p_on THEN INSERT INTO open_wait_table (users_id) VALUES (v_me) ON CONFLICT (users_id) DO UPDATE SET told_at = NULL;
  ELSE DELETE FROM open_wait_table WHERE users_id = v_me; END IF;
  RETURN jsonb_build_object('status', 'Open.ok', 'told', p_on);
END $f$;

-- Opening day, by us: a notice to everyone who asked and for whom it is open now. Safe to run again.
CREATE OR REPLACE FUNCTION public._open_tell()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE n int;
BEGIN
  WITH who AS (SELECT w.users_id FROM open_wait_table w JOIN users_table u USING (users_id) LEFT JOIN country_table c USING (country_id)
                WHERE w.told_at IS NULL AND _open_here('Features.quiz_taking', w.users_id, lower(c.country_two_iso_code)) FOR UPDATE OF w),
       sent AS (INSERT INTO notification_table (users_id, kind, once_key, facts) SELECT users_id, 'games_open', 'games_open:' || current_date, '{}' FROM who ON CONFLICT (users_id, once_key) DO NOTHING)
  UPDATE open_wait_table w SET told_at = now() FROM who WHERE who.users_id = w.users_id;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $f$;

REVOKE ALL ON FUNCTION public._open_here(text, uuid, text), public._open_tell(), public.what_is_open(text), public.open_tell_me(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.what_is_open(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.open_tell_me(boolean) TO authenticated;
COMMIT;
NOTIFY pgrst, 'reload schema';
