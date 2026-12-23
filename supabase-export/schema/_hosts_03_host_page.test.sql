-- _hosts_03 TEST (dry run): rolled back.
BEGIN;
CREATE OR REPLACE FUNCTION public.host_page(p_locale text, p_host_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_03 (5.4j steps 3-4): a host's page and badges, for anyone signed in.
DECLARE v_uid uuid := auth.uid(); v_approved int; v_plays int; v_groups int; v_upheld int; v_followers int;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Host.sign_up'); END IF;
  IF NOT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_host_id) THEN RETURN jsonb_build_object('status', 'Host.not_found'); END IF;
  SELECT count(*) INTO v_approved FROM questions_table q
  WHERE EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) c WHERE c.value = p_host_id::text)
    AND EXISTS (SELECT 1 FROM jsonb_each_text(q.approval_status) a WHERE a.value = 'Approval.approved');
  SELECT count(*) INTO v_plays FROM question_tracker_table t
  JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
  JOIN questions_table q ON q.questions_id = pqt.questions_id
  WHERE EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) c WHERE c.value = p_host_id::text);
  SELECT count(*) INTO v_groups FROM share_group_table g
  WHERE g.share_group_owner = p_host_id AND g.share_group_closed_at IS NULL
    AND (SELECT count(*) FROM share_group_member_table m WHERE m.share_group_id = g.share_group_id) >= 5;
  SELECT count(*) INTO v_upheld FROM question_correction_table WHERE creator_id = p_host_id;
  SELECT count(*) INTO v_followers FROM users_followers_table WHERE users_creator_id = p_host_id;
  RETURN jsonb_build_object(
    'status', 'Host.ok',
    'host', get_user_fields(p_host_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
    'you', p_host_id = v_uid,
    'followers', v_followers,
    'you_follow', EXISTS (SELECT 1 FROM users_followers_table WHERE users_creator_id = p_host_id AND users_id = v_uid),
    'approved_questions', v_approved,
    'plays', v_plays,
    'topics', COALESCE((
      SELECT jsonb_agg(x.j ORDER BY x.n DESC) FROM (
        SELECT jsonb_build_object('topics_id', t.topics_id, 'topics_identity', (SELECT translation FROM translate(t.topics_identity, p_locale)),
                 'topics_image', t.topics_image,
                 'questions', (SELECT count(*) FROM questions_table q WHERE q.topics_id = t.topics_id AND (SELECT translation FROM translate(q.approval_status, p_locale)) = 'Approval.approved'),
                 'practice', (SELECT count(*) FROM questions_table q WHERE q.topics_id = t.topics_id AND q.questions_bank = 'practice' AND (SELECT translation FROM translate(q.approval_status, p_locale)) = 'Approval.approved')) AS j,
               (SELECT count(*) FROM questions_table q WHERE q.topics_id = t.topics_id) AS n
        FROM topics_table t
        WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) c WHERE c.value = p_host_id::text)
          AND t.topics_visible AND t.visibility = 'public'
          AND (SELECT translation FROM translate(t.approval_status, p_locale)) = 'Approval.approved'
        LIMIT 30) x), '[]'::jsonb),
    'badges', (SELECT COALESCE(jsonb_agg(b), '[]'::jsonb) FROM (
        SELECT 'Badge.first_question' AS b WHERE v_approved >= 1
        UNION ALL SELECT 'Badge.ten_questions' WHERE v_approved >= 10
        UNION ALL SELECT 'Badge.hundred_plays' WHERE v_plays >= 100
        UNION ALL SELECT 'Badge.group_host' WHERE v_groups >= 1
        UNION ALL SELECT 'Badge.trusted' WHERE v_approved >= 10 AND v_upheld = 0) s));
END;
$function$;

REVOKE ALL ON FUNCTION public.host_page(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.host_page(text, uuid) TO authenticated;

DO $test$
DECLARE v_host uuid; v_me uuid; r jsonb;
BEGIN
  SELECT (q.questions_created_by->>'en')::uuid INTO v_host FROM questions_table q WHERE q.questions_created_by ? 'en'
  GROUP BY 1 ORDER BY count(*) DESC LIMIT 1;
  SELECT users_id INTO v_me FROM users_table WHERE users_id <> v_host LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_me, 'role', 'authenticated')::text, true);
  r := host_page('en', v_host);
  IF r->>'status' <> 'Host.ok' OR (r->>'approved_questions')::int < 1 OR NOT (r->'badges' ? 'Badge.first_question') THEN RAISE EXCEPTION 'TEST: %', left(r::text, 400); END IF;
  IF host_page('en', gen_random_uuid())->>'status' <> 'Host.not_found' THEN RAISE EXCEPTION 'TEST: missing host'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK approved=% plays=% topics=% badges=%', r->>'approved_questions', r->>'plays', jsonb_array_length(r->'topics'), r->'badges';
END
$test$;
ROLLBACK;
