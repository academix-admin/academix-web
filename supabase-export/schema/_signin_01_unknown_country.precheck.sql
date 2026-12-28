-- One row, all true: the live check is the one in our copy, it runs when a session is made, and sign-in is on.
SELECT (SELECT md5(replace(prosrc, E'\r', '')) FROM pg_proc WHERE oid = 'public.gate_new_session()'::regprocedure) = '3b61de81992691e6b24e4ee9b74b3e91' AS known,
  EXISTS (SELECT 1 FROM pg_trigger WHERE tgfoid = 'public.gate_new_session()'::regprocedure AND tgrelid = 'auth.sessions'::regclass AND tgenabled <> 'D') AS runs,
  (SELECT features_active FROM public.features_table WHERE features_checker = 'Features.sign_in') AS sign_in_on;
