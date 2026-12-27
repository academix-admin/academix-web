-- Reads only. true, true, true: the sign-in service keeps its proofs where _pin_01_reset looks, codes are written as 'otp', and this role can read them.
SELECT has_table_privilege('postgres', 'auth.mfa_amr_claims', 'SELECT') AS can_read,
       (SELECT count(*) = 4 FROM information_schema.columns WHERE table_schema = 'auth' AND table_name = 'mfa_amr_claims' AND column_name IN ('session_id', 'authentication_method', 'created_at', 'updated_at')) AS columns_there,
       (SELECT bool_or(authentication_method = 'otp') FROM auth.mfa_amr_claims) AS codes_are_otp,
       (SELECT jsonb_object_agg(authentication_method, n) FROM (SELECT authentication_method, count(*) n FROM auth.mfa_amr_claims GROUP BY 1) x) AS methods;
