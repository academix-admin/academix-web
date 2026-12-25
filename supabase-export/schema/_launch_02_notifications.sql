-- _launch_02_notifications: what happened while you were away (ACADEMIX_PLAN Part X, row 4).
-- One table, written only by triggers on events that already happen; read by three functions.
-- A row holds a kind and its facts, never a sentence: the apps say it in the reader's language.
-- A trigger here can never stop the money or the game it watches: every failure is swallowed.
BEGIN;
CREATE TABLE IF NOT EXISTS public.notification_table (
  notification_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id        uuid NOT NULL REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  kind            text NOT NULL CHECK (kind IN ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit',
                                                'friend_request', 'friend_accepted', 'friend_joined', 'tonight')),
  facts           jsonb NOT NULL DEFAULT '{}'::jsonb,
  once_key        text NOT NULL,                       -- the event's own id: the same event never tells twice
  created_at      timestamptz NOT NULL DEFAULT now(),
  read_at         timestamptz,
  UNIQUE (users_id, once_key)
);
CREATE INDEX IF NOT EXISTS notification_table_newest ON public.notification_table (users_id, created_at DESC, notification_id DESC);
CREATE INDEX IF NOT EXISTS notification_table_unread ON public.notification_table (users_id) WHERE read_at IS NULL;
CREATE INDEX IF NOT EXISTS notification_table_age ON public.notification_table (created_at);
ALTER TABLE public.notification_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notification_table FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._notify(p_user uuid, p_kind text, p_once text, p_facts jsonb)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
BEGIN
  IF p_user IS NULL THEN RETURN; END IF;
  INSERT INTO public.notification_table (users_id, kind, once_key, facts) VALUES (p_user, p_kind, p_once, coalesce(p_facts, '{}'::jsonb))
  ON CONFLICT (users_id, once_key) DO NOTHING;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify %: %', p_kind, SQLERRM;
END $f$;

-- A game ended (each player's place and prize) or was cancelled (entries are back).
CREATE OR REPLACE FUNCTION public._notify_on_game()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_done boolean := OLD.pools_completed_at IS NULL AND NEW.pools_completed_at IS NOT NULL;
        v_off  boolean := NEW.pools_job = 'PoolJob.cancelled' AND OLD.pools_job IS DISTINCT FROM NEW.pools_job;
BEGIN
  IF NOT (v_done OR v_off) THEN RETURN NULL; END IF;
  INSERT INTO notification_table (users_id, kind, once_key, facts)
  SELECT m.users_id, CASE WHEN v_done THEN 'game_result' ELSE 'game_cancelled' END, 'game:' || NEW.pools_id,
         jsonb_build_object('pools_id', NEW.pools_id, 'topics_id', NEW.topics_id, 'topic', t.topics_identity)
         || CASE WHEN v_done THEN jsonb_build_object('rank', m.pools_members_rank, 'won', m.pools_members_price) ELSE jsonb_build_object('entry', c.challenge_price) END
    FROM pools_members_table m
    JOIN topics_table t ON t.topics_id = NEW.topics_id
    JOIN challenge_table c ON c.challenge_id = NEW.challenge_id
   WHERE m.pools_id = NEW.pools_id
  ON CONFLICT (users_id, once_key) DO NOTHING;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_game %: %', NEW.pools_id, SQLERRM; RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS notify_on_game ON public.pools_table;
CREATE TRIGGER notify_on_game AFTER UPDATE OF pools_completed_at, pools_job ON public.pools_table FOR EACH ROW EXECUTE FUNCTION public._notify_on_game();

-- A top up or a withdrawal settled, either way.
CREATE OR REPLACE FUNCTION public._notify_on_money()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid; v_in boolean := NEW.transaction_type = 'TransactionType.top_up';
BEGIN
  SELECT users_id INTO v_user FROM payment_profile_table
   WHERE payment_profile_id = CASE WHEN v_in THEN NEW.payment_profile_receiver_id ELSE NEW.payment_profile_sender_id END;
  PERFORM _notify(v_user, CASE WHEN v_in THEN 'top_up' ELSE 'withdraw' END, 'money:' || NEW.transaction_id,
    jsonb_build_object('transaction_id', NEW.transaction_id, 'ok', NEW.transaction_receiver_status = 'TransactionStatus.success',
                       'amount', CASE WHEN v_in THEN NEW.transaction_receiver_amount ELSE NEW.transaction_sender_amount END));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_money %: %', NEW.transaction_id, SQLERRM; RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS notify_on_money ON public.transaction_table;
CREATE TRIGGER notify_on_money AFTER UPDATE OF transaction_receiver_status ON public.transaction_table FOR EACH ROW
  WHEN (NEW.transaction_type IN ('TransactionType.top_up', 'TransactionType.withdraw')
        AND NEW.transaction_receiver_status IN ('TransactionStatus.success', 'TransactionStatus.failed')
        AND OLD.transaction_receiver_status IS DISTINCT FROM NEW.transaction_receiver_status)
  EXECUTE FUNCTION public._notify_on_money();

-- Play credit that arrives on its own (invites, an upheld report). What a person claims they have just seen.
CREATE OR REPLACE FUNCTION public._notify_on_credit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  PERFORM _notify(NEW.users_id, 'play_credit', 'credit:' || NEW.redeem_code_id,
    jsonb_build_object('amount', NEW.redeem_code_amount, 'source', NEW.redeem_code_source, 'expires', NEW.redeem_code_expires));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_credit: %', SQLERRM; RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS notify_on_credit ON public.redeem_code_table;
CREATE TRIGGER notify_on_credit AFTER INSERT ON public.redeem_code_table FOR EACH ROW
  WHEN (NEW.redeem_code_source IN ('REFERRAL', 'REPORT')) EXECUTE FUNCTION public._notify_on_credit();

-- Friends: asked, accepted, or joined Academix on your invite.
CREATE OR REPLACE FUNCTION public._notify_on_friend()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_other uuid := CASE WHEN NEW.friend_requested_by = NEW.friend_low THEN NEW.friend_high ELSE NEW.friend_low END;
        v_to uuid; v_about uuid; v_kind text;
BEGIN
  IF NEW.friend_status = 'pending' AND TG_OP = 'INSERT' THEN
    v_to := v_other; v_about := NEW.friend_requested_by; v_kind := 'friend_request';
  ELSIF NEW.friend_status = 'active' AND TG_OP = 'INSERT' AND NEW.friend_source = 'referral' THEN
    v_to := v_other; v_about := NEW.friend_requested_by; v_kind := 'friend_joined';
  ELSIF NEW.friend_status = 'active' AND TG_OP = 'UPDATE' AND OLD.friend_status = 'pending' THEN
    v_to := NEW.friend_requested_by; v_about := v_other; v_kind := 'friend_accepted';
  ELSE RETURN NULL; END IF;
  PERFORM _notify(v_to, v_kind, v_kind || ':' || v_about,
    (SELECT jsonb_build_object('users_id', users_id, 'name', users_names, 'image', users_image) FROM users_table WHERE users_id = v_about));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_friend: %', SQLERRM; RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS notify_on_friend ON public.friend_table;
CREATE TRIGGER notify_on_friend AFTER INSERT OR UPDATE OF friend_status ON public.friend_table FOR EACH ROW EXECUTE FUNCTION public._notify_on_friend();

-- The page: newest first, 30 at a time (send back `next` for the page after).
CREATE OR REPLACE FUNCTION public.notification_list(p_locale text DEFAULT 'en', p_after jsonb DEFAULT NULL, p_limit int DEFAULT 30)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_me uuid := auth.uid(); v_n int := least(greatest(coalesce(p_limit, 30), 1), 50);
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Notifications.sign_in', 'items', '[]'::jsonb, 'next', NULL); END IF;
  RETURN (WITH p AS (SELECT * FROM notification_table n WHERE n.users_id = v_me
                       AND (p_after IS NULL OR (n.created_at, n.notification_id) < ((p_after->>'at')::timestamptz, (p_after->>'id')::uuid))
                     ORDER BY n.created_at DESC, n.notification_id DESC LIMIT v_n)
    SELECT jsonb_build_object('status', 'Notifications.ok',
      'items', coalesce(jsonb_agg(jsonb_build_object('id', notification_id, 'kind', kind, 'at', created_at, 'read', read_at IS NOT NULL,
        'facts', CASE WHEN jsonb_typeof(facts->'topic') = 'object' THEN facts || jsonb_build_object('topic', (SELECT translation FROM translate(facts->'topic', p_locale))) ELSE facts END)
        ORDER BY created_at DESC, notification_id DESC), '[]'::jsonb),
      'next', CASE WHEN count(*) = v_n THEN (SELECT jsonb_build_object('at', created_at, 'id', notification_id) FROM p ORDER BY created_at, notification_id LIMIT 1) END)
    FROM p);
END $f$;

-- The bell. Counts to 100 and stops.
CREATE OR REPLACE FUNCTION public.notification_unread()
 RETURNS int LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT count(*)::int FROM (SELECT 1 FROM notification_table WHERE users_id = auth.uid() AND read_at IS NULL LIMIT 100) x
$f$;

-- Opening the page reads what it showed: everything up to its newest row, not one that lands meanwhile.
CREATE OR REPLACE FUNCTION public.notification_read(p_up_to timestamptz)
 RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  UPDATE notification_table SET read_at = now() WHERE users_id = auth.uid() AND read_at IS NULL AND created_at <= p_up_to;
  RETURN notification_unread();
END $f$;

REVOKE ALL ON FUNCTION public._notify(uuid, text, text, jsonb), public._notify_on_game(), public._notify_on_money(), public._notify_on_credit(), public._notify_on_friend() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notification_list(text, jsonb, int), public.notification_unread(), public.notification_read(timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notification_list(text, jsonb, int), public.notification_unread(), public.notification_read(timestamptz) TO authenticated, service_role;

-- 90 days is kept: the results, statements and friends pages hold the full history.
SELECT cron.schedule('notification-cleanup', '20 3 * * *', $c$DELETE FROM public.notification_table WHERE created_at < now() - INTERVAL '90 days'$c$);
COMMIT;
