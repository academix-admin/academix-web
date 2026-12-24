BEGIN;
CREATE OR REPLACE FUNCTION public._credit_pot_of(p_source text, p_description text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT CASE upper(coalesce(p_source, ''))
    WHEN 'STREAK' THEN 'streak' WHEN 'MISSION' THEN 'mission' WHEN 'ACHIEVEMENT' THEN 'achievement'
    WHEN 'LEVEL' THEN 'level' WHEN 'REFERRAL' THEN 'invite' WHEN 'REPORT' THEN 'report'
    WHEN 'ADVERT' THEN 'advert' WHEN 'HUNT' THEN 'hunt' ELSE 'promo' END
$function$;
CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL::text, p_pot text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_cut numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_advert_cut')::numeric, 0.40);
        v_split jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_pot_split')::jsonb, '{}'::jsonb);
        k text; v text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0
     OR (p_pot IS NOT NULL AND p_pot NOT IN ('streak', 'mission', 'achievement', 'level', 'invite', 'report', 'promo', 'advert', 'hunt')) THEN
    RETURN jsonb_build_object('status', 'Treasury.bad_request');
  END IF;
  IF p_source = 'advert' THEN
    PERFORM _treasury_post('fund', round(p_amount * (1 - v_cut), 2), 'advert', NULL, NULL, auth.uid(), p_note, 'advert');
    PERFORM _treasury_fill(round(p_amount * v_cut, 2), 'advert cut', NULL, p_note);
  ELSIF p_pot IS NOT NULL THEN
    PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note, p_pot);
  ELSE
    FOR k, v IN SELECT * FROM jsonb_each_text(v_split) LOOP
      PERFORM _treasury_post('fund', round(p_amount * v::numeric, 2), p_source, NULL, NULL, auth.uid(), p_note, k);
    END LOOP;
  END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok', 'pots', (SELECT jsonb_object_agg(pot, balance) FROM credit_pot_table));
END $function$;
DROP FUNCTION IF EXISTS public.label_next(text); DROP FUNCTION IF EXISTS public.label_answer(uuid, text); DROP FUNCTION IF EXISTS public.label_standing();
DROP FUNCTION IF EXISTS public._label_standing(uuid); DROP FUNCTION IF EXISTS public._label_cfg(text, numeric);
DROP TABLE IF EXISTS public.label_ticket_table; DROP TABLE IF EXISTS public.label_worker_table;
DELETE FROM public.platform_config_table WHERE config_key LIKE 'label\_%';
COMMIT;
