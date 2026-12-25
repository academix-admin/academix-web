-- schema:   public
-- function: _treasury_fill(p_income numeric, p_source text, p_pool uuid, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_fill(p_income numeric, p_source text, p_pool uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_map jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'income_map')::jsonb, '{}'::jsonb);
        v_split jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_pot_split')::jsonb, '{}'::jsonb);
        e text; ev text; k text; v text; v_env numeric; v_part numeric; v_total numeric := 0;
BEGIN
  IF coalesce(p_income, 0) <= 0 THEN RETURN 0; END IF;
  FOR e, ev IN SELECT * FROM jsonb_each_text(v_map) LOOP
    v_env := round(p_income * ev::numeric, 2);
    CONTINUE WHEN v_env <= 0;
    PERFORM _income_post('income', e, v_env, p_source, p_pool, NULL, p_note);
    IF e = 'rewards' THEN
      FOR k, v IN SELECT * FROM jsonb_each_text(v_split) LOOP
        v_part := round(v_env * v::numeric, 2);
        IF v_part > 0 THEN
          PERFORM _treasury_post('fund', v_part, p_source, NULL, p_pool, NULL, p_note, k);
          v_total := v_total + v_part;
        END IF;
      END LOOP;
      PERFORM _income_post('spend', e, v_total, p_source, p_pool, NULL, 'to the play credit pots');
    END IF;
  END LOOP;
  RETURN v_total;
END $function$

