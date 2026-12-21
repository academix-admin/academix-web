-- schema:   public
-- function: trg_fn_friend_on_referral()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.trg_fn_friend_on_referral()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.users_referred_id IS NOT NULL AND NEW.users_referred_id <> NEW.users_id
     AND (TG_OP = 'INSERT' OR OLD.users_referred_id IS DISTINCT FROM NEW.users_referred_id) THEN
    INSERT INTO public.friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source, friend_since)
    VALUES (least(NEW.users_id, NEW.users_referred_id), greatest(NEW.users_id, NEW.users_referred_id),
            NEW.users_id, 'active', 'referral', now())
    ON CONFLICT (friend_low, friend_high) DO UPDATE
      SET friend_status = 'active', friend_since = coalesce(public.friend_table.friend_since, now());
  END IF;
  RETURN NEW;
EXCEPTION WHEN others THEN
  -- A friendship never blocks a sign-up.
  RAISE NOTICE 'trg_fn_friend_on_referral: %', SQLERRM;
  RETURN NEW;
END;
$function$;
