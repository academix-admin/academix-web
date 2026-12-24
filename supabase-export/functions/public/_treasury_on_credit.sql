-- schema:   public
-- function: _treasury_on_credit()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_on_credit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_avail numeric;
BEGIN
  IF NEW.redeem_code_backing IS NOT NULL THEN RETURN NEW; END IF;          -- set by the caller (tests, imports)
  IF NEW.redeem_code_source = 'ENTRY' OR NEW.redeem_code_description = 'USER CODE' THEN
    NEW.redeem_code_backing := 'derived';                                   -- split off a credit already backed
    RETURN NEW;
  END IF;
  IF NEW.redeem_code_source = 'GROUP' THEN                                  -- a host's own money backs it
    PERFORM _treasury_post('fund', NEW.redeem_code_amount, 'host', NEW.redeem_code_id, NULL, NEW.users_id);
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, 'GROUP', NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'host';
    RETURN NEW;
  END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT available INTO v_avail FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  IF v_avail >= NEW.redeem_code_amount THEN
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'backed';
  ELSE
    NEW.redeem_code_backing := 'waiting';
    NEW.redeem_code_active := FALSE;                                         -- usable once backed
    UPDATE credit_treasury_table SET waiting = waiting + NEW.redeem_code_amount, updated_at = now() WHERE currency = 'ADC';
  END IF;
  RETURN NEW;
END $function$;
