-- schema:   public
-- function: quiz_sweep_overdue_pools()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.quiz_sweep_overdue_pools()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_01: moves on a pool whose step is over by more than 90 seconds. The external scheduler
-- fires each step once; if that step failed (update_pool_status swallows the error and rolls back),
-- nothing fired again and the pool stayed "in play" or "starting" for ever. Safe to run any time:
-- update_pool_status locks the pool and ignores a step that has already moved on.
DECLARE
    r RECORD;
    n INT := 0;
BEGIN
    FOR r IN
        SELECT pools_id, pools_job
        FROM pools_table
        WHERE pools_job IN ('PoolJob.waiting', 'PoolJob.start_pool', 'PoolJob.pool_period')
          AND pools_status <> 'Pools.closed'   -- settled already (one March 2026 pool kept a stale step)
          AND pools_job_end_at::TIMESTAMPTZ < NOW() - INTERVAL '90 seconds'
        ORDER BY pools_job_end_at
        LIMIT 50
    LOOP
        PERFORM update_pool_status(r.pools_id, r.pools_job);
        n := n + 1;
    END LOOP;
    RETURN n;
END;
$function$;
