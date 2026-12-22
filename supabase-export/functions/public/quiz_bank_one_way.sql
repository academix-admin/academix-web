-- schema:   public
-- function: quiz_bank_one_way()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.quiz_bank_one_way()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF OLD.questions_bank = 'practice' AND NEW.questions_bank IS DISTINCT FROM 'practice' THEN
    RAISE EXCEPTION 'quiz_bank_one_way: a practice question never goes back into paid games' USING errcode = '42501';
  END IF;
  RETURN NEW;
END;
$function$

