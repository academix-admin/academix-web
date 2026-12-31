SELECT position('v_count := coalesce(v.failed_attempts, 0) + 1;' IN pg_get_functiondef('public.pin_take_try(uuid)'::regprocedure)) > 0 AS ready;
