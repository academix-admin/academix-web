-- schema:   public
-- function: hunt_code_add(p_hunt uuid, p_code text, p_hint text, p_reward numeric, p_max_finds integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.hunt_code_add(p_hunt uuid, p_code text, p_hint text, p_reward numeric, p_max_finds integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  IF length(regexp_replace(coalesce(p_code, ''), '\s', '', 'g')) < 5 OR coalesce(trim(p_hint), '') = '' OR coalesce(p_reward, 0) <= 0 OR coalesce(p_max_finds, 0) <= 0
     OR NOT EXISTS (SELECT 1 FROM hunt_table WHERE hunt_id = p_hunt) THEN
    RETURN jsonb_build_object('status', 'Hunt.bad_request');
  END IF;
  INSERT INTO hunt_code_table (hunt_id, code_hash, hint, reward, max_finds) VALUES (p_hunt, public._hunt_hash(p_code), trim(p_hint), p_reward, p_max_finds);
  RETURN jsonb_build_object('status', 'Hunt.code_added');
EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Hunt.code_taken');
END $function$;
