DO $t$ BEGIN
  IF NOT _internal_path('/rpc/get_user_login_record') OR NOT _internal_path('/rpc/get_partial_user_record') OR _internal_path('/rpc/sign_in_contact') OR NOT _internal_path('/rpc/get_user_fields') THEN RAISE EXCEPTION 'TEST the list'; END IF;
END $t$;
