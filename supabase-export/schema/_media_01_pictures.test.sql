DO $t$ DECLARE u uuid; other uuid; r jsonb; base text := 'https://iewqfmkngcgayxbbnpiz.supabase.co/storage/v1/object/public/pictures/'; pic text := gen_random_uuid()::text || '.jpg'; v_ok boolean; v_id text;
BEGIN
  SELECT users_id INTO u FROM users_table WHERE country_id IS NOT NULL ORDER BY users_id LIMIT 1;
  SELECT users_id INTO other FROM users_table WHERE users_id <> u LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  r := advert_my_save(jsonb_build_object('title', 'A', 'category', 'app', 'pricing', 'view', 'bid', 10, 'image_url', base || u || '/' || pic));
  IF r->>'status' <> 'Ads.saved' THEN RAISE EXCEPTION 'TEST my own picture %', r; END IF;
  v_id := r->>'campaign_id';
  FOREACH pic IN ARRAY ARRAY['https://example.com/a.jpg', base || other || '/' || gen_random_uuid() || '.jpg', base || u || '/../x.jpg', 'https://evil.supabase.co/storage/v1/object/public/pictures/' || u || '/' || gen_random_uuid() || '.jpg'] LOOP
    r := advert_my_save(jsonb_build_object('title', 'A', 'category', 'app', 'pricing', 'view', 'bid', 10, 'image_url', pic));
    IF r->>'status' <> 'Ads.bad_picture' THEN RAISE EXCEPTION 'TEST a picture from elsewhere was taken: % %', pic, r; END IF;
  END LOOP;
  UPDATE advert_campaign_table SET image_url = 'https://example.com/old.jpg' WHERE campaign_id = v_id::uuid;
  r := advert_my_save(jsonb_build_object('campaign_id', v_id, 'title', 'B', 'category', 'app', 'pricing', 'view', 'bid', 10, 'image_url', 'https://example.com/old.jpg'));
  IF r->>'status' <> 'Ads.saved' THEN RAISE EXCEPTION 'TEST an older advert keeps its picture %', r; END IF;
  IF NOT picture_room() THEN RAISE EXCEPTION 'TEST room at the start'; END IF;
  SET LOCAL ROLE authenticated;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('pictures', u || '/' || gen_random_uuid() || '.webp');
  FOREACH pic IN ARRAY ARRAY[other || '/' || gen_random_uuid() || '.jpg', u || '/' || gen_random_uuid() || '.svg', u || '/me.jpg'] LOOP
    BEGIN
      INSERT INTO storage.objects (bucket_id, name) VALUES ('pictures', pic); v_ok := true;
    EXCEPTION WHEN insufficient_privilege THEN v_ok := false; END;
    IF v_ok THEN RAISE EXCEPTION 'TEST the store took %', pic; END IF;
  END LOOP;
  UPDATE storage.objects SET name = 'x' WHERE bucket_id = 'pictures';
  IF FOUND THEN RAISE EXCEPTION 'TEST a picture could be changed'; END IF;
  RESET ROLE;
  INSERT INTO storage.objects (bucket_id, name) SELECT 'pictures', u || '/' || gen_random_uuid() || '.jpg' FROM generate_series(1, 40);
  IF picture_room() THEN RAISE EXCEPTION 'TEST forty a day'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', other, 'role', 'authenticated')::text, true);
  IF NOT picture_room() THEN RAISE EXCEPTION 'TEST one person''s pictures counted for another'; END IF;
END $t$;
