-- schema:   public
-- function: _bank_draw_sample()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._bank_draw_sample()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN NEW.bank_draft_sample := NEW.bank_draft_passed AND random() < 0.1; END IF;
  RETURN NEW;
END $function$;
