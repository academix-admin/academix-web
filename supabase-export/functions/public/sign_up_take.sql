-- schema:   public
-- function: sign_up_take(p_ticket uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.sign_up_take(p_ticket uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  UPDATE public.sign_up_ticket_table SET used_at = now() WHERE ticket = p_ticket AND used_at IS NULL AND made_at > now() - interval '30 minutes';
  RETURN FOUND;
END $function$

