SELECT to_regclass('public.daily_fact_table') IS NULL AS table_is_new, to_regprocedure('public.get_daily_fact(text)') IS NULL AS fn_is_new;
