-- schema:   public
-- function: question_draft_log(p_user_id uuid, p_topic_id uuid, p_drafts integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.question_draft_log(p_user_id uuid, p_topic_id uuid, p_drafts integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT (coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres')) THEN
    RAISE EXCEPTION 'not_authorized' USING errcode = '42501';
  END IF;
  INSERT INTO question_draft_log_table (users_id, topics_id, drafts) VALUES (p_user_id, p_topic_id, LEAST(GREATEST(COALESCE(p_drafts, 0), 0), 10));
END;
$function$

