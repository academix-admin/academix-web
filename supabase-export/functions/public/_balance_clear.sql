-- schema:   public
-- function: _balance_clear(p_list jsonb, p_why text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._balance_clear(p_list jsonb, p_why text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
END $function$

