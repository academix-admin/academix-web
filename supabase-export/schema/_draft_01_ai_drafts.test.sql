BEGIN;

CREATE TABLE IF NOT EXISTS public.question_draft_log_table (
  draft_id   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id   uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  topics_id  uuid NOT NULL,
  drafts     int NOT NULL CHECK (drafts BETWEEN 0 AND 10),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS question_draft_log_user_idx ON public.question_draft_log_table (users_id, created_at DESC);
ALTER TABLE public.question_draft_log_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.question_draft_log_table FROM anon, authenticated;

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
$function$;

CREATE OR REPLACE FUNCTION public.question_draft_log(p_user_id uuid, p_topic_id uuid, p_drafts int)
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
$function$;

REVOKE ALL ON FUNCTION public.question_draft_context(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.question_draft_log(uuid, uuid, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.question_draft_context(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.question_draft_log(uuid, uuid, int) TO service_role;

DO $t$ DECLARE v_creator uuid; v_student uuid; v_topic uuid; r jsonb;
BEGIN
  SELECT ut.users_id INTO v_creator FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id WHERE rt.roles_level >= 2 LIMIT 1;
  SELECT ut.users_id INTO v_student FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id WHERE rt.roles_level < 2 LIMIT 1;
  SELECT topics_id INTO v_topic FROM questions_table GROUP BY topics_id ORDER BY count(*) DESC LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_creator, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN PERFORM question_draft_context(v_creator, v_topic); RAISE EXCEPTION 'TEST a user called it directly'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '{"role": "service_role"}', true);
  r := question_draft_context(v_creator, v_topic);
  IF r->>'status' <> 'Draft.ok' OR jsonb_array_length(r->'existing') < 1 THEN RAISE EXCEPTION 'TEST creator: %', left(r::text, 300); END IF;
  IF v_student IS NOT NULL AND question_draft_context(v_student, v_topic)->>'status' <> 'Draft.not_allowed' THEN RAISE EXCEPTION 'TEST student drafted'; END IF;
  PERFORM question_draft_log(v_creator, v_topic, 3);
  IF (question_draft_context(v_creator, v_topic)->>'used_today')::int < 1 THEN RAISE EXCEPTION 'TEST log not counted'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK topic=% existing=% locale=%', r->>'topic', jsonb_array_length(r->'existing'), r->>'locale';
END $t$;
ROLLBACK;
