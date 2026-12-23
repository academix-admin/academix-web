-- schema:   public
-- function: _share_reward_on_claim()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_reward_on_claim()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: a guest's play moved to their new account (share_claim): a reward waiting for them is paid.
BEGIN
  UPDATE share_reward_winner_table SET users_id = NEW.share_attempt_player
  WHERE share_attempt_id = NEW.share_attempt_id AND status = 'pending';
  IF FOUND THEN PERFORM _share_reward_pay(NEW.share_quiz_id, NEW.share_attempt_player); END IF;
  RETURN NEW;
END;
$function$;
