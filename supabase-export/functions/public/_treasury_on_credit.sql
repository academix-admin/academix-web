-- schema:   public
-- function: _treasury_on_credit()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_on_credit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_pot text; v_left numeric;
BEGIN
  IF NEW.redeem_code_backing IS NOT NULL THEN RETURN NEW; END IF;          -- set by the caller (tests, imports)
  IF NEW.redeem_code_source = 'ENTRY' OR NEW.redeem_code_description = 'USER CODE' THEN
    NEW.redeem_code_backing := 'derived';                                   -- split off a credit already given
    RETURN NEW;
  END IF;
  IF NEW.redeem_code_source = 'GROUP' THEN                                  -- a host's own money pays it
    PERFORM _treasury_post('fund', NEW.redeem_code_amount, 'host', NEW.redeem_code_id, NULL, NEW.users_id);
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, 'GROUP', NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'host';
    RETURN NEW;
  END IF;
  v_pot := _credit_pot_of(NEW.redeem_code_source, NEW.redeem_code_description);
  INSERT INTO credit_pot_table (pot) VALUES (v_pot) ON CONFLICT (pot) DO NOTHING;
  SELECT balance INTO v_left FROM credit_pot_table WHERE pot = v_pot FOR UPDATE;
  IF v_left < NEW.redeem_code_amount THEN
    RAISE EXCEPTION 'Credit.pot_empty' USING DETAIL = v_pot;
  END IF;
  PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id, NULL, v_pot);
  NEW.redeem_code_backing := 'backed';
  RETURN NEW;
END $function$;
