DO $t$
DECLARE v_at timestamptz := now(); v text[];
BEGIN
  SELECT array_agg(public.tsid(v_at)) INTO v FROM generate_series(1, 5000);
  ASSERT (SELECT count(DISTINCT x) FROM unnest(v) x) = 5000, 'five thousand in the same instant, and no two alike';
  ASSERT (SELECT bool_and(x ~ '^[0-9a-f]{16}[0-9A-Za-z]{11}$') FROM unnest(v) x), 'the same shape as before';
  ASSERT NOT EXISTS (SELECT 1 FROM unnest(v) x WHERE x LIKE '%00000000000'), 'never all zeros';
  ASSERT public.tsid(v_at) < public.tsid(v_at + interval '1 millisecond'), 'later still sorts later';
END $t$;
