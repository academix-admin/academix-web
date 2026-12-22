-- _quiz_08_practice_available: is a practice round possible on this topic (5.4d step 6).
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
COMMIT;
