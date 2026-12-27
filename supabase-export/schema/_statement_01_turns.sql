-- _statement_01_turns: how many statements one person may have mailed (27 Dec 2026). A statement goes to any address its owner types, from
-- Academix's own mailbox, and nothing limited it: 5 an hour and 20 a day. Only the statement service can ask.
BEGIN;
CREATE TABLE IF NOT EXISTS public.statement_turn_table (
  users_id uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  asked_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS statement_turn_person_idx ON public.statement_turn_table (users_id, asked_at DESC);
ALTER TABLE public.statement_turn_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.statement_turn_table FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.statement_turn_table TO service_role;

CREATE OR REPLACE FUNCTION public.take_statement_turn(p_user_id uuid) RETURNS boolean
LANGUAGE plpgsql SET search_path TO 'public' AS $f$
BEGIN
  -- One at a time for one person, so many asked at once are still counted.
  PERFORM pg_advisory_xact_lock(hashtextextended('statement:' || p_user_id, 0));
  DELETE FROM statement_turn_table WHERE users_id = p_user_id AND asked_at < now() - interval '1 day';
  IF (SELECT count(*) >= 20 OR count(*) FILTER (WHERE asked_at > now() - interval '1 hour') >= 5 FROM statement_turn_table WHERE users_id = p_user_id) THEN RETURN false; END IF;
  INSERT INTO statement_turn_table (users_id) VALUES (p_user_id);
  RETURN true;
END $f$;
REVOKE ALL ON FUNCTION public.take_statement_turn(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.take_statement_turn(uuid) TO service_role;
COMMIT;
