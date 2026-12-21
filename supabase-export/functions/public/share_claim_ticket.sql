-- schema:   public
-- function: share_claim_ticket()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_claim_ticket()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_token text;
BEGIN
  IF v_uid IS NULL OR NOT public.is_guest() THEN
    RAISE EXCEPTION 'share_guest_only';
  END IF;
  SELECT share_claim_token INTO v_token FROM public.share_claim_table
   WHERE share_claim_guest = v_uid AND share_claim_used IS NULL
     AND share_claim_created > now() - interval '6 days'
   ORDER BY share_claim_created DESC LIMIT 1;
  IF v_token IS NULL THEN
    v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
    INSERT INTO public.share_claim_table (share_claim_token, share_claim_guest) VALUES (v_token, v_uid);
  END IF;
  RETURN jsonb_build_object('ticket', v_token);
END;
$function$

