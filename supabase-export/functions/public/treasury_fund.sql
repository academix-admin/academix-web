-- schema:   public
-- function: treasury_fund(p_amount numeric, p_source text, p_note text, p_pot text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
     OR (p_pot IS NOT NULL AND p_pot NOT IN ('streak', 'mission', 'achievement', 'level', 'invite', 'report', 'promo', 'advert', 'hunt', 'labelling')) THEN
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
END $function$

