-- One row, all true.
SELECT to_regclass('public.sign_up_ticket_table') IS NULL AND to_regprocedure('public.sign_up_ticket()') IS NULL AS names_free,
  to_regclass('public.sign_in_try_table') IS NOT NULL AS tries_there,
  pg_get_functiondef('public.guest_allowed_path(text)'::regprocedure) LIKE '%sign_in_contact|recovery_contact)$%' AS guest_list_as_expected;
