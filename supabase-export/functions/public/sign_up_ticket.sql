-- schema:   public
-- function: sign_up_ticket()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.sign_up_ticket()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_place text := md5('sign_up:' || coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-')); v_ticket uuid;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(v_place));   -- one at a time for a place, so a burst cannot slip past the count
  DELETE FROM public.sign_up_ticket_table WHERE place = v_place AND made_at < now() - interval '1 day';
  IF (SELECT count(*) FROM public.sign_up_ticket_table WHERE place = v_place AND made_at > now() - interval '1 hour') >= 300 THEN
    RETURN jsonb_build_object('status', 'SignUp.wait');
  END IF;
  INSERT INTO public.sign_up_ticket_table (place) VALUES (v_place) RETURNING ticket INTO v_ticket;
  RETURN jsonb_build_object('status', 'SignUp.ticket', 'ticket', v_ticket);
END $function$

