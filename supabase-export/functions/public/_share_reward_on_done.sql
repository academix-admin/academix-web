-- schema:   public
-- function: _share_reward_on_done()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_reward_on_done()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: a play just finished. If the quiz has a reward with places left and the play reached the pass
-- mark, the player wins the next place (first come); an account is paid now, a guest when they sign up.
DECLARE r share_reward_table; v_total int; v_taken int;
BEGIN
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = NEW.share_quiz_id AND status = 'funded' FOR UPDATE;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_total := GREATEST(cardinality(NEW.share_attempt_order), 1);
  IF NEW.share_attempt_correct * 100 < r.pass_pct * v_total THEN RETURN NEW; END IF;
  IF NEW.share_attempt_player = r.host_id THEN RETURN NEW; END IF;
  SELECT count(*) INTO v_taken FROM share_reward_winner_table WHERE share_quiz_id = NEW.share_quiz_id AND status IN ('paid', 'pending', 'failed');
  IF v_taken >= r.winners THEN RETURN NEW; END IF;
  INSERT INTO share_reward_winner_table (share_quiz_id, users_id, share_attempt_id, place, status)
  VALUES (NEW.share_quiz_id, NEW.share_attempt_player, NEW.share_attempt_id, v_taken + 1, 'pending')
  ON CONFLICT DO NOTHING;
  IF FOUND AND NOT NEW.share_attempt_guest THEN PERFORM _share_reward_pay(NEW.share_quiz_id, NEW.share_attempt_player); END IF;
  RETURN NEW;
END;
$function$;
