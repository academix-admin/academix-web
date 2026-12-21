-- schema:   public
-- function: _share_question_json(p_attempt share_attempt_table)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_question_json(p_attempt share_attempt_table)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'id', q.share_question_id,
    'body', q.share_question_body,
    'options', (
      SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body)
                       ORDER BY md5(p_attempt.share_attempt_id::text || o.share_option_id::text))
        FROM public.share_option_table o
       WHERE o.share_question_id = q.share_question_id))
    FROM public.share_question_table q
   WHERE q.share_question_id = p_attempt.share_attempt_order[p_attempt.share_attempt_index + 1];
$function$

