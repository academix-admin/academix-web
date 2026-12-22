-- schema:   public
-- function: integrity_decide(p_locale text, p_hold_id uuid, p_decision text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.integrity_decide(p_locale text, p_hold_id uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); h prize_hold_table;
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Hold.not_allowed');
  END IF;
  SELECT * INTO h FROM prize_hold_table WHERE prize_hold_id = p_hold_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Hold.not_found'); END IF;
  IF h.users_id = v_user THEN RETURN jsonb_build_object('status', 'Hold.not_allowed'); END IF;
  IF h.hold_status <> 'held' THEN RETURN jsonb_build_object('status', 'Hold.decided', 'hold_status', h.hold_status); END IF;
  IF p_decision = 'release' THEN
    IF public._integrity_pay(p_hold_id, v_user, false, p_note) THEN
      RETURN jsonb_build_object('status', 'Hold.released');
    END IF;
    RETURN jsonb_build_object('status', 'Hold.payment_failed');
  ELSIF p_decision = 'void' THEN
    IF v_user = ANY (h.void_votes) THEN RETURN jsonb_build_object('status', 'Hold.already_voted'); END IF;
    UPDATE prize_hold_table SET void_votes = void_votes || v_user, decided_note = COALESCE(p_note, decided_note)
    WHERE prize_hold_id = p_hold_id RETURNING * INTO h;
    IF cardinality(h.void_votes) >= 2 THEN
      UPDATE prize_hold_table SET hold_status = 'voided', decided_by = v_user, decided_at = now() WHERE prize_hold_id = p_hold_id;
      UPDATE pools_members_table SET pools_members_paid_amount = -(h.amount) WHERE pools_id = h.pools_id AND users_id = h.users_id;
      RETURN jsonb_build_object('status', 'Hold.voided');
    END IF;
    RETURN jsonb_build_object('status', 'Hold.void_pending', 'votes', cardinality(h.void_votes));
  END IF;
  RETURN jsonb_build_object('status', 'Hold.bad_decision');
END;
$function$

