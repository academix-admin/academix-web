DO $t$
DECLARE g jsonb; p record;
BEGIN
  g := get_scheduled_game('en');
  ASSERT g ->> 'status' = 'Games.ok' AND (g ->> 'price')::numeric = 200 AND (g ->> 'min_players')::int = 6, 'everybody finds it: ' || g::text;
  ASSERT (g ->> 'starts_at')::timestamptz = '2027-01-02 20:00:00+01', 'at 8pm: ' || (g ->> 'starts_at');
  SELECT * INTO p FROM pools_table WHERE pools_id = (g ->> 'pools_id')::uuid;
  ASSERT p.pools_status = 'Pools.open' AND p.pools_job = 'PoolJob.waiting' AND p.pools_job_end_at::timestamptz BETWEEN '2027-01-02 19:59:50+01' AND '2027-01-02 20:00:10+01', 'and it waits until then: ' || p.pools_job || ' ' || p.pools_job_end_at;
  ASSERT schedule_daily_game(DATE '2027-01-03') ->> 'status' = 'Games.off', 'the next day has none';
END $t$;
