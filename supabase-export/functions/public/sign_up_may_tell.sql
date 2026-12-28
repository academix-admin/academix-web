-- schema:   public
-- function: sign_up_may_tell(p_email text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.sign_up_may_tell(p_email text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_who text := md5('sign_up_tell:' || lower(btrim(coalesce(p_email, ''))));
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(v_who));
  DELETE FROM public.sign_in_try_table WHERE who = v_who AND at < now() - interval '1 day';
  IF (SELECT count(*) FROM public.sign_in_try_table WHERE who = v_who) >= 3 THEN RETURN false; END IF;
  INSERT INTO public.sign_in_try_table (who, place) VALUES (v_who, 'sign_up');
  RETURN true;
END $function$

