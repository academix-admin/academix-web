-- Marks off. Shields given stay (they are _feed_01's column); seals and requests go, so export them first if any matter.
BEGIN;
DO $$
DECLARE e record; v_def text;
BEGIN
  FOR e IN SELECT * FROM (VALUES
    ('public._feed_quiz_json(uuid,uuid,text)', '''seal'', _seal(f.maker), ', ''),
    ('public._feed_quiz_json(uuid,uuid,text)', ' ''asked'', CASE WHEN f.maker <> p_uid THEN NULL WHEN f.ask_no_at IS NOT NULL THEN ''no'' WHEN f.ask_at IS NOT NULL THEN ''waiting'' END,', ''),
    ('public.feed_search(text,text,integer)', ' ''seal'', _seal(x.users_id),', ''),
    ('public.host_page(text,uuid)', ' ''seal'', _seal(p_host_id),', ''),
    ('public.share_get_quiz(text)', ', ''seal'', public._seal(u.users_id)', '')) v(f, was, now) LOOP
    v_def := replace(pg_get_functiondef(e.f::regprocedure), chr(13), '');
    IF position(e.was IN v_def) = 0 THEN RAISE EXCEPTION '% changed since; stop and look', e.f; END IF;
    EXECUTE replace(v_def, e.was, e.now);
  END LOOP;
END $$;
DELETE FROM public.notification_table WHERE kind IN ('verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked');
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight'));
DROP TRIGGER seal_on_rename ON public.users_table;
DROP FUNCTION public.verify_status(), public.verify_send(text, text, text), public.verify_withdraw(), public.verify_queue(int), public.verify_decide(uuid, boolean, text), public.verify_remove(uuid), public._seal_on_rename(),
  public._seal_end(uuid, text), public._seal(uuid), public._verify_code(uuid), public.feed_ask_check(uuid), public.feed_ask_queue(int), public.feed_ask_decide(uuid, boolean);
DROP TABLE public.verify_request_table, public.verified_table;
ALTER TABLE public.feed_quiz_table DROP COLUMN ask_at, DROP COLUMN ask_no_at;
COMMIT;
