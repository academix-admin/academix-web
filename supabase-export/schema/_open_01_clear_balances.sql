-- _open_01_clear_balances: take named balances to zero, and keep what each one was (30 Dec 2026). Accounts from the testing months still hold coins nobody
-- paid for, and withdrawals are open: paying one out would use money that real people put in.
-- Server only. Each balance must be exactly what was looked at, or nothing at all changes. The way back is the row it leaves.
BEGIN;
CREATE TABLE public.balance_clear_table (
  balance_clear_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL, had numeric NOT NULL, why text NOT NULL CHECK (char_length(why) BETWEEN 3 AND 200), at timestamptz NOT NULL DEFAULT now(), undone_at timestamptz
);
ALTER TABLE public.balance_clear_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.balance_clear_table FROM PUBLIC, anon, authenticated;

-- p_list: [{"id": "…", "has": 12.34}], rounded to two places.
CREATE FUNCTION public._balance_clear(p_list jsonb, p_why text) RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE x jsonb; v uuid; v_has numeric; v_sum numeric := 0; v_done uuid[] := '{}';
BEGIN
  FOR x IN SELECT value FROM jsonb_array_elements(p_list) LOOP
    v := (x ->> 'id')::uuid;
    SELECT users_balance_amount INTO v_has FROM personal.users_balance_table WHERE users_id = v FOR UPDATE;
    IF NOT FOUND OR round(v_has, 2) IS DISTINCT FROM (x ->> 'has')::numeric THEN RAISE EXCEPTION 'balance_changed: % has %, expected %', v, round(v_has, 2), x ->> 'has'; END IF;
    INSERT INTO balance_clear_table (users_id, had, why) VALUES (v, v_has, p_why);
    UPDATE personal.users_balance_table SET users_balance_amount = 0 WHERE users_id = v;
    v_sum := v_sum + v_has; v_done := v_done || v;
  END LOOP;
  -- The money check compares balances with payments: these now differ on purpose, so it is told why.
  INSERT INTO money_watch_table AS w (kind, ref, measure, facts, known_at, known_note) SELECT f.kind, f.ref, f.measure, f.facts, now(), p_why FROM _money_found() f WHERE f.kind = 'balance' AND f.ref = ANY (SELECT unnest(v_done)::text)
    ON CONFLICT (kind, ref) DO UPDATE SET measure = excluded.measure, facts = excluded.facts, last_at = now(), ended_at = NULL, known_at = now(), known_by = NULL, known_note = excluded.known_note;
  RETURN v_sum;
END $f$;
-- Gives one back: adds what was taken, on top of whatever they have earned since.
CREATE FUNCTION public._balance_unclear(p_id uuid) RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE c balance_clear_table;
BEGIN
  UPDATE balance_clear_table SET undone_at = now() WHERE balance_clear_id = p_id AND undone_at IS NULL RETURNING * INTO c;
  IF c.users_id IS NULL THEN RAISE EXCEPTION 'nothing to give back'; END IF;
  UPDATE personal.users_balance_table SET users_balance_amount = users_balance_amount + c.had WHERE users_id = c.users_id;
  RETURN c.had;
END $f$;
REVOKE ALL ON FUNCTION public._balance_clear(jsonb, text), public._balance_unclear(uuid) FROM PUBLIC, anon, authenticated;
COMMIT;
