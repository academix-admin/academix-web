DO $t$ DECLARE u uuid; v uuid; q uuid; o uuid; base text := 'https://iewqfmkngcgayxbbnpiz.supabase.co/storage/v1/object/public/pictures/'; mine text; bad text;
BEGIN
  SET LOCAL session_replication_role = replica;   -- the sample question points at rows the sample does not have
  SELECT users_id INTO u FROM users_table ORDER BY users_id LIMIT 1;
  SELECT users_id INTO v FROM users_table WHERE users_id <> u LIMIT 1;
  SELECT questions_id INTO q FROM questions_table LIMIT 1;
  UPDATE questions_table SET questions_created_by = jsonb_build_object('en', u, 'default', u), approval_status = '{"en":"Approval.open"}', questions_image = NULL WHERE questions_id = q;
  INSERT INTO options_table (questions_id, options_is_correct, options_identity) VALUES (q, true, '{"en":"Yes"}') RETURNING options_id INTO o;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  mine := base || u || '/' || gen_random_uuid() || '.jpg';
  IF NOT update_question_image('en', q, mine) OR NOT update_option_image('en', o, mine) THEN RAISE EXCEPTION 'TEST my own picture was refused'; END IF;
  FOREACH bad IN ARRAY ARRAY['https://example.com/a.jpg', base || v || '/' || gen_random_uuid() || '.jpg', ''] LOOP
    IF update_question_image('en', q, bad) OR update_option_image('en', o, bad) THEN RAISE EXCEPTION 'TEST took %', bad; END IF;
  END LOOP;
  IF (SELECT questions_image FROM questions_table WHERE questions_id = q) IS DISTINCT FROM mine THEN RAISE EXCEPTION 'TEST the refused one replaced it'; END IF;
  IF NOT update_question_image('en', q, NULL) OR NOT update_question_image('en', q, mine) THEN RAISE EXCEPTION 'TEST taking it off and back before approval'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  IF update_question_image('en', q, NULL) THEN RAISE EXCEPTION 'TEST somebody else changed it'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  UPDATE questions_table SET approval_status = '{"en":"Approval.approved"}' WHERE questions_id = q;
  IF update_question_image('en', q, NULL) OR update_option_image('en', o, NULL) THEN RAISE EXCEPTION 'TEST changed after approval'; END IF;
END $t$;
