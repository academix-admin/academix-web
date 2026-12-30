-- schema:   public
-- function: _phone_proved(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._phone_proved(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM personal.phone_proof_table f JOIN public.users_table u ON u.users_id = f.users_id
                  WHERE f.users_id = p_user AND f.phone = public._phone_digits(u.users_phone)) $function$

