-- schema:   public
-- function: _notify_on_game()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._notify_on_game()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_done boolean := OLD.pools_completed_at IS NULL AND NEW.pools_completed_at IS NOT NULL;
        v_off  boolean := NEW.pools_job = 'PoolJob.cancelled' AND OLD.pools_job IS DISTINCT FROM NEW.pools_job;
BEGIN
  IF NOT (v_done OR v_off) THEN RETURN NULL; END IF;
  INSERT INTO notification_table (users_id, kind, once_key, facts)
  SELECT m.users_id, CASE WHEN v_done THEN 'game_result' ELSE 'game_cancelled' END, 'game:' || NEW.pools_id,
         jsonb_build_object('pools_id', NEW.pools_id, 'topics_id', NEW.topics_id, 'topic', t.topics_identity)
         || CASE WHEN v_done THEN jsonb_build_object('rank', m.pools_members_rank, 'won', m.pools_members_price) ELSE jsonb_build_object('entry', c.challenge_price) || CASE WHEN OLD.pools_job = 'PoolJob.pool_period' THEN '{"why": "nobody"}' ELSE '{}' END::jsonb END
    FROM pools_members_table m
    JOIN topics_table t ON t.topics_id = NEW.topics_id
    JOIN challenge_table c ON c.challenge_id = NEW.challenge_id
   WHERE m.pools_id = NEW.pools_id
  ON CONFLICT (users_id, once_key) DO NOTHING;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_game %: %', NEW.pools_id, SQLERRM; RETURN NULL;
END $function$

