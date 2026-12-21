-- schema:   public
-- function: get_my_work()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_my_work()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_out jsonb;
BEGIN
  WITH mine AS (
    SELECT q.questions_id, q.questions_identity,
           (SELECT je.value FROM jsonb_each_text(q.approval_status) je LIMIT 1) AS approval,
           EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) je WHERE je.value = v_me::text) AS made,
           EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_reviewed_by) je WHERE je.value = v_me::text) AS checked
      FROM public.questions_table q
     WHERE EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) je WHERE je.value = v_me::text)
        OR EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_reviewed_by) je WHERE je.value = v_me::text)
  ),
  played AS (
    SELECT pq.questions_id, count(t.*) AS answers,
           count(t.*) FILTER (WHERE t.question_tracker_question_status = 'Question.completed') AS right_answers,
           count(DISTINCT pq.pools_id) AS pools
      FROM public.pools_question_table pq
      LEFT JOIN public.question_tracker_table t ON t.pools_question_id = pq.pools_question_id
     WHERE pq.questions_id IN (SELECT questions_id FROM mine)
     GROUP BY pq.questions_id
  )
  SELECT jsonb_build_object(
    'made',     (SELECT count(*) FROM mine WHERE made),
    'checked',  (SELECT count(*) FROM mine WHERE checked),
    'live',     (SELECT count(*) FROM mine WHERE made AND approval = 'Approval.approved'),
    'waiting',  (SELECT count(*) FROM mine WHERE made AND approval IN ('Approval.open', 'Approval.reserved', 'Approval.evaluate')),
    'sent_back',(SELECT count(*) FROM mine WHERE made AND approval NOT IN ('Approval.approved', 'Approval.open', 'Approval.reserved', 'Approval.evaluate')),
    'answers',  (SELECT coalesce(sum(answers), 0) FROM played),
    'right_rate', (SELECT CASE WHEN sum(answers) > 0 THEN round(sum(right_answers)::numeric / sum(answers), 3) END FROM played),
    'pools',    (SELECT coalesce(sum(pools), 0) FROM played),
    'top', (SELECT coalesce(jsonb_agg(jsonb_build_object(
               'questions_id', m.questions_id, 'text', m.questions_identity, 'answers', p.answers,
               'right_rate', CASE WHEN p.answers > 0 THEN round(p.right_answers::numeric / p.answers, 3) END,
               'pools', p.pools, 'made', m.made) ORDER BY p.answers DESC), '[]'::jsonb)
              FROM (SELECT * FROM played ORDER BY answers DESC LIMIT 5) p JOIN mine m ON m.questions_id = p.questions_id))
  INTO v_out;
  RETURN v_out;
END;
$function$

