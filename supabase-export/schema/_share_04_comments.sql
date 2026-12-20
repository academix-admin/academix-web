-- Share loop S4 (ACADEMIX_PLAN Part VIII §10.5): comments under a shared quiz. ("Playing now" is
-- Realtime presence on the quiz's channel and needs nothing here.)
--
-- Decided 20 Dec: anyone reads; posting needs an account (guests read, sign up to post), so every
-- comment is traceable. Moderation from the first day:
--   - 1 to 280 characters, no links (the usual spam), at most 5 a minute and 60 a day per person;
--   - Report: three different people reporting a comment hides it;
--   - Hide: the comment's author, or the quiz's maker on their own quiz, hides it (kept, not
--     deleted, so a report can still be looked into).
-- A new comment is broadcast on Realtime topic `share:<code>` (event `comment`), so open pages update
-- without polling.
--
-- Errors: share_sign_up_required, share_not_found, share_comment_invalid, share_comment_links,
-- share_comment_slow, share_not_owner.
-- Rollback: _share_04_comments.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only)
SELECT to_regclass('public.share_quiz_table') IS NOT NULL AS has_s2,
       to_regclass('public.share_comment_table') IS NULL AS name_free;

-- ---------------------------------------------------------------- APPLY
BEGIN;

CREATE TABLE public.share_comment_table (
  share_comment_id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  share_quiz_id         uuid NOT NULL REFERENCES public.share_quiz_table (share_quiz_id) ON DELETE CASCADE,
  share_comment_author  uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  share_comment_body    text NOT NULL CHECK (char_length(share_comment_body) BETWEEN 1 AND 280),
  share_comment_created timestamptz NOT NULL DEFAULT clock_timestamp(),
  share_comment_hidden  timestamptz,
  share_comment_hidden_by text CHECK (share_comment_hidden_by IN ('author', 'maker', 'reports'))
);
CREATE INDEX share_comment_quiz_idx ON public.share_comment_table (share_quiz_id, share_comment_created DESC, share_comment_id DESC);
CREATE INDEX share_comment_author_idx ON public.share_comment_table (share_comment_author, share_comment_created DESC);

CREATE TABLE public.share_comment_report_table (
  share_comment_id   uuid NOT NULL REFERENCES public.share_comment_table (share_comment_id) ON DELETE CASCADE,
  share_report_by    uuid NOT NULL,
  share_report_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (share_comment_id, share_report_by)
);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['share_comment_table', 'share_comment_report_table'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format(
      'CREATE POLICY ax_no_guests ON public.%I AS RESTRICTIVE FOR ALL TO authenticated '
      'USING (NOT (SELECT public.is_guest())) WITH CHECK (NOT (SELECT public.is_guest()))', t);
  END LOOP;
END $$;

-- The account that may post or report: signed in, not a guest, with a profile.
CREATE OR REPLACE FUNCTION public._share_account()
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE
 SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.is_guest()
     OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  RETURN v_uid;
END;
$function$;
REVOKE ALL ON FUNCTION public._share_account() FROM PUBLIC, anon, authenticated;

-- Comments on a quiz, newest first, a page at a time. The cursor is the last one shown: its created_at
-- and id (two comments can share a time, so time alone would skip or repeat one at a page edge).
CREATE OR REPLACE FUNCTION public.share_comments(p_code text, p_before timestamptz DEFAULT NULL, p_before_id uuid DEFAULT NULL, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_limit int := greatest(1, least(coalesce(p_limit, 30), 50));
  v_rows jsonb;
  v_more boolean;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  WITH page AS (
    SELECT c.*, u.users_username, u.users_image
      FROM public.share_comment_table c
      JOIN public.users_table u ON u.users_id = c.share_comment_author
     WHERE c.share_quiz_id = v_quiz.share_quiz_id
       AND c.share_comment_hidden IS NULL
       AND (p_before IS NULL OR (c.share_comment_created, c.share_comment_id) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
     ORDER BY c.share_comment_created DESC, c.share_comment_id DESC
     LIMIT v_limit + 1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', share_comment_id,
           'name', users_username,
           'image', users_image,
           'body', share_comment_body,
           'created_at', share_comment_created,
           'mine', share_comment_author = v_uid,
           'by_maker', share_comment_author = v_quiz.share_quiz_owner)
           ORDER BY share_comment_created DESC, share_comment_id DESC) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM (SELECT page.*, row_number() OVER (ORDER BY share_comment_created DESC, share_comment_id DESC) AS rn FROM page) p;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'more', coalesce(v_more, false),
    'can_post', v_uid IS NOT NULL AND NOT public.is_guest()
                AND EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid),
    'is_maker', v_uid IS NOT NULL AND v_uid = v_quiz.share_quiz_owner);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_post_comment(p_code text, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_quiz public.share_quiz_table;
  v_body text := regexp_replace(btrim(coalesce(p_body, '')), '\s+', ' ', 'g');
  v_id uuid;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF char_length(v_body) NOT BETWEEN 1 AND 280 THEN
    RAISE EXCEPTION 'share_comment_invalid';
  END IF;
  IF v_body ~* '(https?://|www\.|\.(com|ng|net|org|io|co|xyz|link|ly)(/|\s|$))' THEN
    RAISE EXCEPTION 'share_comment_links';
  END IF;
  IF (SELECT count(*) FROM public.share_comment_table
       WHERE share_comment_author = v_uid AND share_comment_created > now() - interval '1 minute') >= 5
     OR (SELECT count(*) FROM public.share_comment_table
          WHERE share_comment_author = v_uid AND share_comment_created > now() - interval '1 day') >= 60 THEN
    RAISE EXCEPTION 'share_comment_slow';
  END IF;

  INSERT INTO public.share_comment_table (share_quiz_id, share_comment_author, share_comment_body)
  VALUES (v_quiz.share_quiz_id, v_uid, v_body)
  RETURNING share_comment_id INTO v_id;

  BEGIN
    PERFORM realtime.send(jsonb_build_object('code', v_quiz.share_quiz_code), 'comment', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object('id', v_id);
END;
$function$;

-- Three different people reporting a comment hides it.
CREATE OR REPLACE FUNCTION public.share_report_comment(p_comment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_reports int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.share_comment_table WHERE share_comment_id = p_comment_id AND share_comment_hidden IS NULL) THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  INSERT INTO public.share_comment_report_table (share_comment_id, share_report_by)
  VALUES (p_comment_id, v_uid) ON CONFLICT DO NOTHING;
  SELECT count(*) INTO v_reports FROM public.share_comment_report_table WHERE share_comment_id = p_comment_id;
  IF v_reports >= 3 THEN
    UPDATE public.share_comment_table SET share_comment_hidden = now(), share_comment_hidden_by = 'reports'
     WHERE share_comment_id = p_comment_id AND share_comment_hidden IS NULL;
  END IF;
  RETURN jsonb_build_object('reported', true, 'hidden', v_reports >= 3);
END;
$function$;

-- The author hides their own comment; the maker hides any comment on their quiz.
CREATE OR REPLACE FUNCTION public.share_hide_comment(p_comment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_c public.share_comment_table;
  v_owner uuid;
BEGIN
  SELECT * INTO v_c FROM public.share_comment_table WHERE share_comment_id = p_comment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  SELECT share_quiz_owner INTO v_owner FROM public.share_quiz_table WHERE share_quiz_id = v_c.share_quiz_id;
  IF v_c.share_comment_author <> v_uid AND v_owner <> v_uid THEN
    RAISE EXCEPTION 'share_not_owner';
  END IF;
  UPDATE public.share_comment_table
     SET share_comment_hidden = coalesce(share_comment_hidden, now()),
         share_comment_hidden_by = coalesce(share_comment_hidden_by, CASE WHEN v_c.share_comment_author = v_uid THEN 'author' ELSE 'maker' END)
   WHERE share_comment_id = p_comment_id;
  RETURN jsonb_build_object('hidden', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.share_comments(text, timestamptz, uuid, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.share_post_comment(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_report_comment(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_hide_comment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_comments(text, timestamptz, uuid, integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_post_comment(text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_report_comment(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_hide_comment(uuid) TO authenticated, service_role;

COMMIT;

NOTIFY pgrst, 'reload schema';
