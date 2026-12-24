-- schema:   public
-- function: _treasury_on_credit()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_on_credit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id);
  NEW.redeem_code_backing := 'backed';
  RETURN NEW;
END $function$;
