DO $t$ DECLARE u uuid; r jsonb; v_c uuid; v_id uuid;
BEGIN
  SELECT users_id, country_id INTO u, v_c FROM users_table WHERE country_id IS NOT NULL LIMIT 1;
  IF u IS NULL THEN RAISE EXCEPTION 'TEST needs a person'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  -- What the page sends for everyone, new and changed.
  r := advert_my_save('{"campaign_id":null,"title":"Everyone","body":null,"category":"app","pricing":"view","bid":10,"min_age":0,"countries":null,"languages":null}');
  IF r->>'status' <> 'Ads.saved' THEN RAISE EXCEPTION 'TEST everyone %', r; END IF; v_id := (r->>'campaign_id')::uuid;
  IF (SELECT countries FROM advert_campaign_table WHERE campaign_id = v_id) IS NOT NULL THEN RAISE EXCEPTION 'TEST everyone has a country'; END IF;
  r := advert_my_save(jsonb_build_object('campaign_id', v_id, 'title', 'One country', 'category', 'app', 'pricing', 'view', 'bid', 10, 'countries', jsonb_build_array(v_c)));
  IF (SELECT countries FROM advert_campaign_table WHERE campaign_id = v_id) IS DISTINCT FROM ARRAY[v_c] THEN RAISE EXCEPTION 'TEST a list %', r; END IF;
  r := advert_my_save(jsonb_build_object('campaign_id', v_id, 'title', 'Back to everyone', 'category', 'app', 'pricing', 'view', 'bid', 10, 'countries', null));
  IF r->>'status' <> 'Ads.saved' OR (SELECT countries FROM advert_campaign_table WHERE campaign_id = v_id) IS NOT NULL THEN RAISE EXCEPTION 'TEST back to everyone %', r; END IF;
END $t$;
