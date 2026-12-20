-- Share loop S3 (ACADEMIX_PLAN Part VIII §10.5): a guest's scores carry over when they sign up.
--
-- Signing up makes a new account (email, phone or Google), not the guest's anonymous user, so the
-- guest's attempts would stay with a user nobody can sign in as. While still a guest, the device asks
-- for a one-time claim ticket (share_claim_ticket) and keeps it. After sign-up, the new account hands it
-- in (share_claim) and the guest's attempts move to the account, under its username. The ticket is the
-- proof: only the guest's device ever held it. It works the same for every way of signing up and needs
-- no change to Supabase's auth settings.
--
-- An attempt is not moved onto a quiz the account made, or one it has already played.
-- Errors: share_sign_up_required (claim as a guest), share_guest_only (ticket for a real account),
-- share_claim_invalid (unknown, used or older than 7 days).
-- Rollback: _share_03_guest_claim.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only)
SELECT to_regclass('public.share_attempt_table') IS NOT NULL AS has_s2,
       to_regclass('public.share_claim_table') IS NULL AS name_free;

-- ---------------------------------------------------------------- APPLY
BEGIN;

CREATE TABLE public.share_claim_table (
  share_claim_token   text PRIMARY KEY,
  share_claim_guest   uuid NOT NULL,
  share_claim_created timestamptz NOT NULL DEFAULT now(),
  share_claim_used    timestamptz,
  share_claim_by      uuid
);
CREATE INDEX share_claim_guest_idx ON public.share_claim_table (share_claim_guest);
ALTER TABLE public.share_claim_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.share_claim_table FROM anon, authenticated;
CREATE POLICY ax_no_guests ON public.share_claim_table AS RESTRICTIVE FOR ALL TO authenticated
  USING (NOT (SELECT public.is_guest())) WITH CHECK (NOT (SELECT public.is_guest()));

-- A guest's ticket: the same unused one while it is fresh, else a new one.
CREATE OR REPLACE FUNCTION public.share_claim_ticket()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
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
$function$;

-- The new account hands in the ticket; the guest's attempts move to it.
CREATE OR REPLACE FUNCTION public.share_claim(p_ticket text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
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
$function$;

REVOKE ALL ON FUNCTION public.share_claim_ticket() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_claim(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_claim_ticket() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_claim(text) TO authenticated, service_role;

COMMIT;

NOTIFY pgrst, 'reload schema';
