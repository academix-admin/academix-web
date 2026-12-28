-- One row: the first three must be true, other_kind_of_password 0.
SELECT to_regprocedure('extensions.crypt(text,text)') IS NOT NULL AS can_check_passwords, to_regclass('public.sign_in_try_table') IS NULL AS name_free, md5(public._internal_path('/rpc/x')::text) IS NOT NULL AS gate_there,
  (SELECT count(*) FROM users_table u JOIN auth.users a ON a.id = u.users_id WHERE coalesce(a.encrypted_password, '') = '') AS no_password, (SELECT count(*) FROM auth.users WHERE encrypted_password <> '' AND encrypted_password !~ '^\$2[aby]\$') AS other_kind_of_password,
  (SELECT count(*) FROM users_table u JOIN auth.users a ON a.id = u.users_id WHERE u.users_login_type = 'UserLoginType.email' AND lower(u.users_email) <> lower(coalesce(a.email, ''))) AS email_differs;
