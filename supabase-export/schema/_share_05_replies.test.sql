-- _share_05 TEST: the migration and its checks in one transaction that always ends in DRYRUN_OK (or a
-- real error), so nothing is kept.
BEGIN;


ALTER TABLE public.share_comment_table
  ADD COLUMN share_comment_parent   uuid REFERENCES public.share_comment_table (share_comment_id) ON DELETE CASCADE,
  ADD COLUMN share_comment_reply_to uuid REFERENCES public.users_table (users_id) ON DELETE SET NULL;
CREATE INDEX share_comment_parent_idx ON public.share_comment_table (share_comment_parent, share_comment_created, share_comment_id)
  WHERE share_comment_parent IS NOT NULL;

-- Top-level comments, newest first, a page at a time, each with its visible reply count.
CREATE OR REPLACE FUNCTION public.share_comments(p_code text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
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
    SELECT c.*, u.users_username, u.users_image,
           (SELECT count(*) FROM public.share_comment_table r
             WHERE r.share_comment_parent = c.share_comment_id AND r.share_comment_hidden IS NULL) AS replies
      FROM public.share_comment_table c
      JOIN public.users_table u ON u.users_id = c.share_comment_author
     WHERE c.share_quiz_id = v_quiz.share_quiz_id
       AND c.share_comment_parent IS NULL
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
           'by_maker', share_comment_author = v_quiz.share_quiz_owner,
           'replies', replies)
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

-- A comment's replies, oldest first (a thread reads top to bottom), a page at a time after a cursor.
CREATE OR REPLACE FUNCTION public.share_comment_replies(p_comment_id uuid, p_after timestamp with time zone DEFAULT NULL::timestamp with time zone, p_after_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 50));
  v_rows jsonb;
  v_more boolean;
BEGIN
  SELECT q.share_quiz_owner INTO v_owner
    FROM public.share_comment_table c
    JOIN public.share_quiz_table q ON q.share_quiz_id = c.share_quiz_id
   WHERE c.share_comment_id = p_comment_id
     AND c.share_comment_parent IS NULL
     AND c.share_comment_hidden IS NULL
     AND q.share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  WITH page AS (
    SELECT r.*, u.users_username, u.users_image, t.users_username AS reply_to_name
      FROM public.share_comment_table r
      JOIN public.users_table u ON u.users_id = r.share_comment_author
      LEFT JOIN public.users_table t ON t.users_id = r.share_comment_reply_to
     WHERE r.share_comment_parent = p_comment_id
       AND r.share_comment_hidden IS NULL
       AND (p_after IS NULL OR (r.share_comment_created, r.share_comment_id) > (p_after, coalesce(p_after_id, '00000000-0000-0000-0000-000000000000'::uuid)))
     ORDER BY r.share_comment_created, r.share_comment_id
     LIMIT v_limit + 1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', share_comment_id,
           'parent', share_comment_parent,
           'name', users_username,
           'image', users_image,
           'body', share_comment_body,
           'reply_to', reply_to_name,
           'created_at', share_comment_created,
           'mine', share_comment_author = v_uid,
           'by_maker', share_comment_author = v_owner)
           ORDER BY share_comment_created, share_comment_id) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM (SELECT page.*, row_number() OVER (ORDER BY share_comment_created, share_comment_id) AS rn FROM page) p;

  RETURN jsonb_build_object('rows', v_rows, 'more', coalesce(v_more, false));
END;
$function$;

DROP FUNCTION public.share_post_comment(text, text);
CREATE FUNCTION public.share_post_comment(p_code text, p_body text, p_parent uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_quiz public.share_quiz_table;
  v_body text := regexp_replace(btrim(coalesce(p_body, '')), '\s+', ' ', 'g');
  v_parent public.share_comment_table;
  v_root uuid;
  v_reply_to uuid;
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

  -- A reply: the comment answered must be on this quiz and in view. Threads are one level deep, so a
  -- reply to a reply joins the same thread and names the person answered.
  IF p_parent IS NOT NULL THEN
    SELECT * INTO v_parent FROM public.share_comment_table
     WHERE share_comment_id = p_parent AND share_quiz_id = v_quiz.share_quiz_id AND share_comment_hidden IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'share_reply_invalid';
    END IF;
    v_root := coalesce(v_parent.share_comment_parent, v_parent.share_comment_id);
    IF v_parent.share_comment_parent IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.share_comment_table
                        WHERE share_comment_id = v_root AND share_comment_hidden IS NULL) THEN
      RAISE EXCEPTION 'share_reply_invalid';
    END IF;
    v_reply_to := CASE WHEN v_parent.share_comment_parent IS NOT NULL AND v_parent.share_comment_author <> v_uid
                       THEN v_parent.share_comment_author END;
  END IF;

  INSERT INTO public.share_comment_table (share_quiz_id, share_comment_author, share_comment_body, share_comment_parent, share_comment_reply_to)
  VALUES (v_quiz.share_quiz_id, v_uid, v_body, v_root, v_reply_to)
  RETURNING share_comment_id INTO v_id;

  BEGIN
    PERFORM realtime.send(jsonb_build_object('code', v_quiz.share_quiz_code, 'parent', v_root), 'comment', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object('id', v_id, 'parent', v_root);
END;
$function$;

REVOKE ALL ON FUNCTION public.share_comment_replies(uuid, timestamptz, uuid, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.share_post_comment(text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_comment_replies(uuid, timestamptz, uuid, integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_post_comment(text, text, uuid) TO authenticated, service_role;


CREATE TEMP TABLE t05 ON COMMIT DROP AS
  SELECT (SELECT share_quiz_code FROM public.share_quiz_table WHERE share_quiz_status = 'open' ORDER BY share_quiz_created_at DESC LIMIT 1) AS code,
         (SELECT u.users_id FROM public.users_table u
           WHERE NOT EXISTS (SELECT 1 FROM public.share_comment_table c WHERE c.share_comment_author = u.users_id AND c.share_comment_created > now() - interval '1 day')
           ORDER BY u.users_created_at LIMIT 1) AS a,
         (SELECT u.users_id FROM public.users_table u
           WHERE NOT EXISTS (SELECT 1 FROM public.share_comment_table c WHERE c.share_comment_author = u.users_id AND c.share_comment_created > now() - interval '1 day')
           ORDER BY u.users_created_at OFFSET 1 LIMIT 1) AS b;
GRANT SELECT ON t05 TO authenticated;
SET LOCAL ROLE authenticated;
DO $t$
DECLARE v_code text; v_a uuid; v_b uuid; top jsonb; r1 jsonb; r2 jsonb; list jsonb; thread jsonb; bad boolean := false;
BEGIN
  SELECT code, a, b INTO v_code, v_a, v_b FROM t05;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  top := public.share_post_comment(v_code, 'Top comment');
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
  r1 := public.share_post_comment(v_code, 'A reply', (top->>'id')::uuid);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  r2 := public.share_post_comment(v_code, 'A reply to the reply', (r1->>'id')::uuid);
  IF r2->>'parent' <> top->>'id' THEN RAISE EXCEPTION 'reply to a reply not filed under the top comment: %', r2; END IF;
  BEGIN PERFORM public.share_post_comment(v_code, 'x', gen_random_uuid()); EXCEPTION WHEN others THEN bad := SQLERRM = 'share_reply_invalid'; END;
  IF NOT bad THEN RAISE EXCEPTION 'unknown parent accepted'; END IF;
  -- The old two-argument call (named) still works.
  PERFORM public.share_post_comment(p_code => v_code, p_body => 'Old client');
  list := public.share_comments(v_code);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(list->'rows') e WHERE e->>'id' IN (r1->>'id', r2->>'id')) THEN
    RAISE EXCEPTION 'replies leaked into the top-level list'; END IF;
  IF (SELECT (e->>'replies')::int FROM jsonb_array_elements(list->'rows') e WHERE e->>'id' = top->>'id') <> 2 THEN
    RAISE EXCEPTION 'reply count wrong: %', list; END IF;
  thread := public.share_comment_replies((top->>'id')::uuid);
  IF jsonb_array_length(thread->'rows') <> 2 OR thread->'rows'->1->>'reply_to' IS NULL THEN
    RAISE EXCEPTION 'thread wrong: %', thread; END IF;
  RAISE EXCEPTION 'DRYRUN_OK top=% replies=% second_reply_to_set=% unknown_parent_refused=%',
    top->>'id' IS NOT NULL, jsonb_array_length(thread->'rows'), thread->'rows'->1->>'reply_to' IS NOT NULL, bad;
END $t$;
ROLLBACK;
