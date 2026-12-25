-- schema:   public
-- function: question_draft_context(p_user_id uuid, p_topic_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.question_draft_context(p_user_id uuid, p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_locale text; v_topic text; v_desc text; v_used int; v_existing jsonb;
BEGIN
  -- Service role only (the Lambda passes the authorizer-verified id).
  IF NOT (coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres')) THEN
    RETURN jsonb_build_object('status', 'Draft.not_allowed');
  END IF;
  BEGIN
    PERFORM public.assert_can_contribute(p_user_id, 'public');
  EXCEPTION WHEN others THEN
    RETURN jsonb_build_object('status', 'Draft.not_allowed');
  END;
  SELECT lower(lt.language_code) INTO v_locale
    FROM users_table ut JOIN language_table lt ON lt.language_id = ut.language_id WHERE ut.users_id = p_user_id;
  SELECT (translate(t.topics_identity, v_locale)).translation INTO v_topic FROM topics_table t WHERE t.topics_id = p_topic_id;
  IF v_topic IS NULL THEN RETURN jsonb_build_object('status', 'Draft.no_topic'); END IF;
  SELECT count(*)::int INTO v_used FROM question_draft_log_table
   WHERE users_id = p_user_id AND created_at > now() - interval '24 hours';
  SELECT COALESCE(jsonb_agg(x.q), '[]'::jsonb) INTO v_existing FROM (
    SELECT (translate(q.questions_identity, v_locale)).translation AS q
      FROM questions_table q WHERE q.topics_id = p_topic_id
     ORDER BY q.questions_created_at DESC NULLS LAST LIMIT 60) x WHERE x.q IS NOT NULL;
  RETURN jsonb_build_object('status', 'Draft.ok', 'locale', COALESCE(v_locale, 'en'), 'topic', v_topic,
                            'existing', v_existing, 'used_today', v_used, 'limit', 30);
END;
$function$

