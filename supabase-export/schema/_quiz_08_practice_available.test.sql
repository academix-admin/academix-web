-- _quiz_08 TEST (dry run): agrees with practice_start for a player with and without enough questions.
BEGIN;
CREATE OR REPLACE FUNCTION public.practice_available(p_locale text, p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_avail int;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  -- The same rule as practice_start: a round needs 3 questions you may practise on the topic.
  SELECT count(*) INTO v_avail FROM (SELECT 1 FROM _practice_eligible(v_user, p_topic_id, p_locale) LIMIT 3) s;
  RETURN jsonb_build_object('status', CASE WHEN v_avail >= 3 THEN 'Practice.available' ELSE 'Practice.not_enough' END);
END;
$function$;
REVOKE ALL ON FUNCTION public.practice_available(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.practice_available(text, uuid) TO authenticated;

DO $test$
DECLARE v_u uuid; v_rich uuid; v_poor uuid; a jsonb; b jsonb;
BEGIN
  -- a creator with 3+ approved questions on a topic, and a topic where they have none
  SELECT u, t INTO v_u, v_rich FROM (
    SELECT (SELECT translation FROM translate(qt.questions_created_by, 'en'))::uuid AS u, qt.topics_id AS t, count(*) n
    FROM questions_table qt WHERE (SELECT translation FROM translate(qt.approval_status, 'en')) = 'Approval.approved'
    GROUP BY 1, 2 HAVING count(*) >= 3 ORDER BY 3 DESC LIMIT 1) s;
  SELECT topics_id INTO v_poor FROM topics_table WHERE topics_id NOT IN (SELECT topics_id FROM questions_table) LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_u, 'role', 'authenticated')::text, true);
  a := practice_available('en', v_rich);
  b := practice_available('en', v_poor);
  IF (SELECT count(*) FROM _practice_eligible(v_u, v_rich, 'en')) >= 3 AND a->>'status' <> 'Practice.available' THEN RAISE EXCEPTION 'TEST: rich %', a; END IF;
  IF b->>'status' <> 'Practice.not_enough' THEN RAISE EXCEPTION 'TEST: poor %', b; END IF;
  PERFORM set_config('request.jwt.claims', '{}', true);
  IF practice_available('en', v_rich)->>'status' <> 'Practice.sign_in' THEN RAISE EXCEPTION 'TEST: signed out'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK rich=% poor=%', a->>'status', b->>'status';
END
$test$;
ROLLBACK;
