-- _open_02_credit_keeps: play credit won while paid games are shut does not run out (owner, 28 Dec 2026: "yes"). Seven days would pass with
-- nothing to spend it on. It is given without an end date, and gets its usual time when games open for that person. Country by country,
-- like the switches: today this is Rwanda. The money stays set aside in its pot, as for any unspent credit.
-- Needs _open_01. Rollback: _open_02_credit_keeps.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
ALTER TABLE public.redeem_code_table ADD COLUMN IF NOT EXISTS redeem_code_kept interval;   -- how long it will last once games open
CREATE INDEX IF NOT EXISTS redeem_code_kept_idx ON public.redeem_code_table (users_id) WHERE redeem_code_kept IS NOT NULL;

CREATE OR REPLACE FUNCTION public._games_open_for(p_user uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT _open_here('Features.quiz_taking', p_user, (SELECT lower(c.country_two_iso_code) FROM users_table u JOIN country_table c USING (country_id) WHERE u.users_id = p_user)) $f$;

CREATE OR REPLACE FUNCTION public._credit_keeps()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NEW.redeem_code_expires > now() AND NOT _games_open_for(NEW.users_id) THEN
    NEW.redeem_code_kept := NEW.redeem_code_expires - now(); NEW.redeem_code_expires := NULL;
  END IF;
  RETURN NEW;
END $f$;
DROP TRIGGER IF EXISTS credit_keeps ON public.redeem_code_table;
CREATE TRIGGER credit_keeps BEFORE INSERT ON public.redeem_code_table FOR EACH ROW WHEN (NEW.redeem_code_expires IS NOT NULL) EXECUTE FUNCTION public._credit_keeps();

-- By us, each time a switch turns: the credit people hold stops running out where games shut, and starts again where they open. Safe to repeat.
CREATE OR REPLACE FUNCTION public._credit_turn()
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE kept int; going int;
BEGIN
  UPDATE redeem_code_table SET redeem_code_kept = redeem_code_expires - now(), redeem_code_expires = NULL
   WHERE redeem_code_active AND redeem_code_expires > now() AND NOT _games_open_for(users_id);
  GET DIAGNOSTICS kept = ROW_COUNT;
  UPDATE redeem_code_table SET redeem_code_expires = now() + redeem_code_kept, redeem_code_kept = NULL
   WHERE redeem_code_kept IS NOT NULL AND _games_open_for(users_id);
  GET DIAGNOSTICS going = ROW_COUNT;
  RETURN jsonb_build_object('kept', kept, 'going', going);
END $f$;
REVOKE ALL ON FUNCTION public._games_open_for(uuid), public._credit_keeps(), public._credit_turn() FROM PUBLIC, anon, authenticated;
SELECT public._credit_turn();
COMMIT;
