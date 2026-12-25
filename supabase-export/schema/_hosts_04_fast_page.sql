-- _hosts_04: a host's page opened every question in the bank several times over (7 s with 25,000 questions). Same answer, one indexed look.
-- Rollback: _hosts_04_fast_page.rollback.sql. Check: _hosts_04_fast_page.test.sql (old and new give the same answer for every maker).
BEGIN;
SET LOCAL lock_timeout = '5s';
CREATE INDEX IF NOT EXISTS questions_created_by_gin ON public.questions_table USING gin (questions_created_by);

CREATE OR REPLACE FUNCTION public.host_page(p_locale text, p_host_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_03 (5.4j steps 3-4): a host's page and badges, for anyone signed in.
DECLARE v_uid uuid := auth.uid(); v_approved int; v_plays int; v_groups int; v_upheld int; v_followers int;
  v_mine jsonpath := format('$.* ? (@ == %s)', to_json(p_host_id::text))::jsonpath;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Host.sign_up'); END IF;
  IF NOT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_host_id) THEN RETURN jsonb_build_object('status', 'Host.not_found'); END IF;
  -- _hosts_04: found by the index, not by opening every question in the bank.
  SELECT count(*) INTO v_approved FROM questions_table q
  WHERE q.questions_created_by @? v_mine AND q.approval_status @? '$.* ? (@ == "Approval.approved")';
  SELECT count(*) INTO v_plays FROM question_tracker_table t
  JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
  JOIN questions_table q ON q.questions_id = pqt.questions_id
  WHERE q.questions_created_by @? v_mine;
  SELECT count(*) INTO v_groups FROM share_group_table g
  WHERE g.share_group_owner = p_host_id AND g.share_group_closed_at IS NULL
    AND (SELECT count(*) FROM share_group_member_table m WHERE m.share_group_id = g.share_group_id) >= 5;
  SELECT count(*) INTO v_upheld FROM question_correction_table WHERE creator_id = p_host_id;
  SELECT count(*) INTO v_followers FROM users_followers_table WHERE users_creator_id = p_host_id;
  RETURN jsonb_build_object(
    'status', 'Host.ok',
    'host', get_user_fields(p_host_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
    'you', p_host_id = v_uid, 'seal', _seal(p_host_id),
    'followers', v_followers,
    'you_follow', EXISTS (SELECT 1 FROM users_followers_table WHERE users_creator_id = p_host_id AND users_id = v_uid),
    'approved_questions', v_approved,
    'plays', v_plays,
    'topics', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('topics_id', x.topics_id, 'topics_identity', (SELECT translation FROM translate(x.topics_identity, p_locale)),
               'topics_image', x.topics_image, 'questions', c.good, 'practice', c.practice) ORDER BY c.n DESC)
        FROM (SELECT t.topics_id, t.topics_identity, t.topics_image FROM topics_table t
               WHERE t.topics_created_by @? v_mine AND t.topics_visible AND t.visibility = 'public'
                 AND coalesce(t.approval_status ->> p_locale, t.approval_status ->> 'en') = 'Approval.approved'
               LIMIT 30) x
        CROSS JOIN LATERAL (SELECT count(*) AS n, count(*) FILTER (WHERE a.ok) AS good, count(*) FILTER (WHERE a.ok AND q.questions_bank = 'practice') AS practice
          FROM questions_table q CROSS JOIN LATERAL (SELECT coalesce(q.approval_status ->> p_locale, q.approval_status ->> 'en') = 'Approval.approved' AS ok) a
         WHERE q.topics_id = x.topics_id) c), '[]'::jsonb),
    'badges', (SELECT COALESCE(jsonb_agg(b), '[]'::jsonb) FROM (
        SELECT 'Badge.first_question' AS b WHERE v_approved >= 1
        UNION ALL SELECT 'Badge.ten_questions' WHERE v_approved >= 10
        UNION ALL SELECT 'Badge.hundred_plays' WHERE v_plays >= 100
        UNION ALL SELECT 'Badge.group_host' WHERE v_groups >= 1
        UNION ALL SELECT 'Badge.trusted' WHERE v_approved >= 10 AND v_upheld = 0) s));
END;
$function$;
COMMIT;
