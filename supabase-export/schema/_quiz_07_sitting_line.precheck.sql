SELECT to_regprocedure('public.my_sitting(text,timestamptz)') IS NULL AS not_yet, to_regprocedure('public._play_grant_rules()') IS NOT NULL AS has_rules;
