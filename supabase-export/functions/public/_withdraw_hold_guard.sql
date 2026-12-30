-- schema:   public
-- function: _withdraw_hold_guard()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._withdraw_hold_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_until timestamptz;
BEGIN
  SELECT max(p.withdraw_hold_until) INTO v_until FROM public.payment_profile_table f JOIN personal.users_login_pin_table p ON p.users_id = f.users_id
   WHERE f.payment_profile_id IN (NEW.payment_profile_sender_id, NEW.payment_profile_receiver_id) AND p.withdraw_hold_until > now();
  -- make_payment reads the time after the colon to say when.
  IF v_until IS NOT NULL THEN RAISE EXCEPTION 'withdraw_hold:%', to_char(v_until AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') USING errcode = 'P0001'; END IF;
  -- _phone_01: money leaves only an account whose phone number is proved.
  IF public._phone_code_on() AND EXISTS (SELECT 1 FROM public.payment_profile_table f WHERE f.payment_profile_id IN (NEW.payment_profile_sender_id, NEW.payment_profile_receiver_id)
       AND NOT public._phone_proved(f.users_id)) THEN RAISE EXCEPTION 'phone_needed' USING errcode = 'P0001'; END IF;
  RETURN NEW;
END $function$

