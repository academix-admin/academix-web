-- _friends_01 TEST: the migration and its checks in one transaction that always ends in DRYRUN_OK (or a
-- real error), so nothing is kept.
BEGIN;


CREATE TABLE public.friend_table (
  friend_low          uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  friend_high         uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  friend_requested_by uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  friend_status       text NOT NULL CHECK (friend_status IN ('pending', 'active')),
  friend_source       text NOT NULL CHECK (friend_source IN ('referral', 'request')),
  friend_created      timestamptz NOT NULL DEFAULT now(),
  friend_since        timestamptz,
  PRIMARY KEY (friend_low, friend_high),
  CHECK (friend_low < friend_high)
);
CREATE INDEX friend_high_idx ON public.friend_table (friend_high);
ALTER TABLE public.friend_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.friend_table FROM anon, authenticated;

-- Signing up with an inviter makes them friends.
CREATE OR REPLACE FUNCTION public.trg_fn_friend_on_referral()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.users_referred_id IS NOT NULL AND NEW.users_referred_id <> NEW.users_id
     AND (TG_OP = 'INSERT' OR OLD.users_referred_id IS DISTINCT FROM NEW.users_referred_id) THEN
    INSERT INTO public.friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source, friend_since)
    VALUES (least(NEW.users_id, NEW.users_referred_id), greatest(NEW.users_id, NEW.users_referred_id),
            NEW.users_id, 'active', 'referral', now())
    ON CONFLICT (friend_low, friend_high) DO UPDATE
      SET friend_status = 'active', friend_since = coalesce(public.friend_table.friend_since, now());
  END IF;
  RETURN NEW;
EXCEPTION WHEN others THEN
  -- A friendship never blocks a sign-up.
  RAISE NOTICE 'trg_fn_friend_on_referral: %', SQLERRM;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.trg_fn_friend_on_referral() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_friend_on_referral
  AFTER INSERT OR UPDATE OF users_referred_id ON public.users_table
  FOR EACH ROW EXECUTE FUNCTION public.trg_fn_friend_on_referral();

-- Everyone already invited becomes friends with their inviter.
INSERT INTO public.friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source, friend_created, friend_since)
SELECT least(u.users_id, u.users_referred_id), greatest(u.users_id, u.users_referred_id), u.users_id, 'active', 'referral',
       coalesce(u.users_created_at::timestamptz, now()), coalesce(u.users_created_at::timestamptz, now())
  FROM public.users_table u
  JOIN public.users_table r ON r.users_id = u.users_referred_id
 WHERE u.users_referred_id <> u.users_id
ON CONFLICT DO NOTHING;

-- The account that may make friends: signed in, not a guest, with a profile.
CREATE OR REPLACE FUNCTION public._friends_account()
 RETURNS uuid
 LANGUAGE plpgsql STABLE
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.is_guest()
     OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid) THEN
    RAISE EXCEPTION 'friends_sign_up_required';
  END IF;
  RETURN v_uid;
END;
$function$;
REVOKE ALL ON FUNCTION public._friends_account() FROM PUBLIC, anon, authenticated;

-- One person as a row: who they are, how you are connected, and (if you invited them) where their
-- invite stands. Shared by the list and by search.
CREATE OR REPLACE FUNCTION public._friend_row(p_me uuid, p_other uuid, p_status text, p_requested_by uuid, p_since timestamptz, p_source text)
 RETURNS jsonb
 LANGUAGE sql STABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'users_id', u.users_id,
    'names', u.users_names,
    'username', u.users_username,
    'image', u.users_image,
    'status', p_status,                                  -- active | pending | none
    'incoming', p_status = 'pending' AND p_requested_by <> p_me,
    'since', p_since,
    'source', p_source,
    'invited_by_me', u.users_referred_id = p_me,
    'invited_me', me.users_referred_id = u.users_id,
    'invite_status', CASE WHEN u.users_referred_id = p_me THEN u.users_referred_status END)
  FROM public.users_table u, public.users_table me
  WHERE u.users_id = p_other AND me.users_id = p_me
$function$;
REVOKE ALL ON FUNCTION public._friend_row(uuid, uuid, text, uuid, timestamptz, text) FROM PUBLIC, anon, authenticated;

-- The Friends list: p_tab 'friends' (active), 'requests' (waiting on you first, then the ones you
-- sent) or 'suggested' (played your quiz / you played theirs). Newest first, a page at a time after a
-- cursor (the last row's `at` and users_id). With p_search, friends matching the name or username.
CREATE OR REPLACE FUNCTION public.friends_list(p_tab text DEFAULT 'friends', p_before timestamptz DEFAULT NULL, p_before_id uuid DEFAULT NULL, p_search text DEFAULT NULL, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 50));
  v_search text := nullif(btrim(coalesce(p_search, '')), '');
  v_rows jsonb;
  v_more boolean;
BEGIN
  WITH mine AS (
    SELECT CASE WHEN f.friend_low = v_me THEN f.friend_high ELSE f.friend_low END AS other, f.*
      FROM public.friend_table f
     WHERE v_me IN (f.friend_low, f.friend_high)
  ),
  played AS (
    -- People with accounts who played my shared quizzes, and makers of the quizzes I played.
    SELECT a.share_attempt_player AS other, max(a.share_attempt_started) AS at
      FROM public.share_attempt_table a
      JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
     WHERE q.share_quiz_owner = v_me AND NOT a.share_attempt_guest AND a.share_attempt_player <> v_me
     GROUP BY a.share_attempt_player
    UNION ALL
    SELECT q.share_quiz_owner, max(a.share_attempt_started)
      FROM public.share_attempt_table a
      JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
     WHERE a.share_attempt_player = v_me AND q.share_quiz_owner <> v_me
     GROUP BY q.share_quiz_owner
  ),
  picked AS (
    SELECT m.other, coalesce(m.friend_since, m.friend_created) AS at, m.friend_status AS status,
           m.friend_requested_by AS requested_by, m.friend_since AS since, m.friend_source AS source,
           CASE WHEN m.friend_requested_by <> v_me THEN 0 ELSE 1 END AS rank_group
      FROM mine m
     WHERE (p_tab = 'friends' AND m.friend_status = 'active')
        OR (p_tab = 'requests' AND m.friend_status = 'pending')
    UNION ALL
    SELECT p.other, max(p.at), 'none', NULL::uuid, NULL::timestamptz, NULL::text, 0
      FROM played p
     WHERE p_tab = 'suggested'
       AND NOT EXISTS (SELECT 1 FROM mine m WHERE m.other = p.other)
       AND EXISTS (SELECT 1 FROM public.users_table u WHERE u.users_id = p.other)
     GROUP BY p.other
  ),
  page AS (
    SELECT pk.*
      FROM picked pk
      JOIN public.users_table u ON u.users_id = pk.other
     WHERE (v_search IS NULL OR u.users_names ILIKE '%' || v_search || '%' OR u.users_username ILIKE '%' || v_search || '%')
       AND (p_before IS NULL OR (pk.at, pk.other) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
     ORDER BY pk.rank_group, pk.at DESC, pk.other DESC
     LIMIT v_limit + 1
  ),
  numbered AS (
    SELECT page.*, row_number() OVER (ORDER BY rank_group, at DESC, other DESC) AS rn FROM page
  )
  SELECT coalesce(jsonb_agg(public._friend_row(v_me, other, status, requested_by, since, source) || jsonb_build_object('at', at)
                            ORDER BY rn) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM numbered;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'more', coalesce(v_more, false),
    'counts', jsonb_build_object(
      'friends',  (SELECT count(*) FROM public.friend_table f WHERE v_me IN (f.friend_low, f.friend_high) AND f.friend_status = 'active'),
      'requests', (SELECT count(*) FROM public.friend_table f WHERE v_me IN (f.friend_low, f.friend_high) AND f.friend_status = 'pending' AND f.friend_requested_by <> v_me),
      'invited',  (SELECT count(*) FROM public.users_table u WHERE u.users_referred_id = v_me)));
END;
$function$;

-- Ask to be friends (or accept, when they asked first). At most 50 asks a day.
CREATE OR REPLACE FUNCTION public.friend_request(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_lo uuid := least(v_me, p_user);
  v_hi uuid := greatest(v_me, p_user);
  v_row public.friend_table;
BEGIN
  IF p_user IS NULL OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = p_user) THEN
    RAISE EXCEPTION 'friends_not_found';
  END IF;
  IF p_user = v_me THEN
    RAISE EXCEPTION 'friends_self';
  END IF;
  SELECT * INTO v_row FROM public.friend_table WHERE friend_low = v_lo AND friend_high = v_hi FOR UPDATE;
  IF FOUND THEN
    IF v_row.friend_status = 'pending' AND v_row.friend_requested_by <> v_me THEN
      UPDATE public.friend_table SET friend_status = 'active', friend_since = now()
       WHERE friend_low = v_lo AND friend_high = v_hi;
      RETURN jsonb_build_object('status', 'active');
    END IF;
    RETURN jsonb_build_object('status', v_row.friend_status);
  END IF;
  IF (SELECT count(*) FROM public.friend_table
       WHERE friend_requested_by = v_me AND friend_source = 'request' AND friend_created > now() - interval '1 day') >= 50 THEN
    RAISE EXCEPTION 'friends_slow';
  END IF;
  INSERT INTO public.friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source)
  VALUES (v_lo, v_hi, v_me, 'pending', 'request');
  RETURN jsonb_build_object('status', 'pending');
END;
$function$;

-- Accept or decline a request someone sent you.
CREATE OR REPLACE FUNCTION public.friend_respond(p_user uuid, p_accept boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_lo uuid := least(v_me, p_user);
  v_hi uuid := greatest(v_me, p_user);
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.friend_table
                  WHERE friend_low = v_lo AND friend_high = v_hi AND friend_status = 'pending' AND friend_requested_by <> v_me) THEN
    RAISE EXCEPTION 'friends_not_found';
  END IF;
  IF p_accept THEN
    UPDATE public.friend_table SET friend_status = 'active', friend_since = now()
     WHERE friend_low = v_lo AND friend_high = v_hi;
    RETURN jsonb_build_object('status', 'active');
  END IF;
  DELETE FROM public.friend_table WHERE friend_low = v_lo AND friend_high = v_hi;
  RETURN jsonb_build_object('status', 'none');
END;
$function$;

-- End a friendship, or take back a request you sent. The referral (who invited whom) is untouched.
CREATE OR REPLACE FUNCTION public.friend_remove(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
BEGIN
  DELETE FROM public.friend_table
   WHERE friend_low = least(v_me, p_user) AND friend_high = greatest(v_me, p_user)
     AND (friend_status = 'active' OR friend_requested_by = v_me);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'friends_not_found';
  END IF;
  RETURN jsonb_build_object('status', 'none');
END;
$function$;

REVOKE ALL ON FUNCTION public.friends_list(text, timestamptz, uuid, text, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.friend_request(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.friend_respond(uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.friend_remove(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.friends_list(text, timestamptz, uuid, text, integer),
                          public.friend_request(uuid), public.friend_respond(uuid, boolean), public.friend_remove(uuid)
  TO authenticated, service_role;


CREATE TEMP TABLE t01 ON COMMIT DROP AS
  SELECT (SELECT users_referred_id FROM public.users_table WHERE users_referred_id IS NOT NULL LIMIT 1) AS a,
         (SELECT users_id FROM public.users_table u WHERE u.users_referred_id IS NULL
            AND u.users_id <> (SELECT users_referred_id FROM public.users_table WHERE users_referred_id IS NOT NULL LIMIT 1)
            AND NOT EXISTS (SELECT 1 FROM public.users_table x WHERE x.users_referred_id = u.users_id)
          ORDER BY users_created_at LIMIT 1) AS b;
GRANT SELECT ON t01 TO authenticated;
SET LOCAL ROLE authenticated;
DO $t$
DECLARE v_a uuid; v_b uuid; l jsonb; r jsonb; n_ref int;
BEGIN
  SELECT a, b INTO v_a, v_b FROM t01;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  l := public.friends_list('friends');
  n_ref := jsonb_array_length(l->'rows');
  IF n_ref < 1 OR NOT (l->'rows'->0->>'invited_by_me')::boolean THEN RAISE EXCEPTION 'backfilled referral friend missing: %', l; END IF;
  r := public.friend_request(v_b);
  IF r->>'status' <> 'pending' THEN RAISE EXCEPTION 'request: %', r; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
  l := public.friends_list('requests');
  IF (l->'counts'->>'requests')::int <> 1 OR NOT (l->'rows'->0->>'incoming')::boolean THEN RAISE EXCEPTION 'incoming: %', l; END IF;
  r := public.friend_respond(v_a, true);
  IF r->>'status' <> 'active' THEN RAISE EXCEPTION 'accept: %', r; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  l := public.friends_list('friends', NULL, NULL, NULL, 20);
  IF jsonb_array_length(l->'rows') <> n_ref + 1 THEN RAISE EXCEPTION 'two-way: %', l; END IF;
  r := public.friend_remove(v_b);
  l := public.friends_list('suggested');
  RAISE EXCEPTION 'DRYRUN_OK referral_friends=% after_accept=% removed=% suggested=%', n_ref, n_ref + 1, r->>'status', jsonb_array_length(l->'rows');
END $t$;
ROLLBACK;
