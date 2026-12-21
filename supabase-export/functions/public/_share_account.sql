-- schema:   public
-- function: _share_account()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_account()
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.is_guest()
     OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  RETURN v_uid;
END;
$function$

