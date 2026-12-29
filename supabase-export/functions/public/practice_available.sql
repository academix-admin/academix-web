-- schema:   public
-- function: practice_available(p_locale text, p_topic_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
  IF v_avail < 3 AND p_locale <> 'en' THEN SELECT count(*) INTO v_avail FROM (SELECT 1 FROM _practice_eligible(v_user, p_topic_id, 'en') LIMIT 3) s; END IF;
  RETURN jsonb_build_object('status', CASE WHEN v_avail >= 3 THEN 'Practice.available' ELSE 'Practice.not_enough' END);
END;
$function$

