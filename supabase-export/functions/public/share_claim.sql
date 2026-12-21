-- schema:   public
-- function: share_claim(p_ticket text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_claim(p_ticket text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_claim public.share_claim_table;
  v_moved int := 0;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  SELECT users_username INTO v_name FROM public.users_table WHERE users_id = v_uid;
  IF v_name IS NULL THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;

  SELECT * INTO v_claim FROM public.share_claim_table WHERE share_claim_token = p_ticket FOR UPDATE;
  IF NOT FOUND OR v_claim.share_claim_used IS NOT NULL
     OR v_claim.share_claim_created < now() - interval '7 days' THEN
    RAISE EXCEPTION 'share_claim_invalid';
  END IF;

  UPDATE public.share_attempt_table a
     SET share_attempt_player = v_uid, share_attempt_name = v_name, share_attempt_guest = false
   WHERE a.share_attempt_player = v_claim.share_claim_guest
     AND NOT EXISTS (SELECT 1 FROM public.share_quiz_table q
                      WHERE q.share_quiz_id = a.share_quiz_id AND q.share_quiz_owner = v_uid)
     AND NOT EXISTS (SELECT 1 FROM public.share_attempt_table mine
                      WHERE mine.share_quiz_id = a.share_quiz_id AND mine.share_attempt_player = v_uid);
  GET DIAGNOSTICS v_moved = ROW_COUNT;

  UPDATE public.share_claim_table SET share_claim_used = now(), share_claim_by = v_uid
   WHERE share_claim_token = p_ticket;

  RETURN jsonb_build_object('moved', v_moved);
END;
$function$

