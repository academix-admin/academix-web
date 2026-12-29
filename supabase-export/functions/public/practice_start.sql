-- schema:   public
-- function: practice_start(p_locale text, p_topic_id uuid, p_count integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_start(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_ids uuid[]; v_n int; v_avail int; v_id uuid; v_today int; v_l text := p_locale;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT count(*) INTO v_today FROM practice_round_table WHERE users_id = v_user AND started_at > now() - INTERVAL '1 day';
  IF v_today >= 60 THEN
    RETURN jsonb_build_object('status', 'Practice.limit');
  END IF;
  v_n := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
  SELECT count(*) INTO v_avail FROM _practice_eligible(v_user, p_topic_id, v_l);
  IF v_avail < 3 AND v_l <> 'en' THEN   -- [_search_02] in English until there are three in their language
    v_l := 'en'; SELECT count(*) INTO v_avail FROM _practice_eligible(v_user, p_topic_id, v_l);
  END IF;
  IF v_avail < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', v_avail, 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  SELECT array_agg(e) INTO v_ids FROM (SELECT e FROM _practice_eligible(v_user, p_topic_id, v_l) e ORDER BY random() LIMIT v_n) s;
  INSERT INTO practice_round_table (users_id, topics_id, questions, locale)
  VALUES (v_user, p_topic_id, v_ids, COALESCE(p_locale, 'en'))
  RETURNING practice_round_id INTO v_id;
  RETURN jsonb_build_object('status', 'Practice.ready', 'practice_round_id', v_id, 'total', cardinality(v_ids),
                            'topic', _practice_topic_json(p_topic_id, p_locale));
END;
$function$

