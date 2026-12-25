-- schema:   public
-- function: _share_insert_quiz(p_owner uuid, p_title text, p_questions jsonb, p_seconds integer, p_group uuid, p_min integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_insert_quiz(p_owner uuid, p_title text, p_questions jsonb, p_seconds integer, p_group uuid, p_min integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_title text := btrim(coalesce(p_title, '')); v_quiz uuid; v_code text; v_q jsonb; v_o jsonb; v_qid uuid; v_qpos int := 0; v_opos int; v_right int;
BEGIN
  -- Check everything before writing anything.
  IF char_length(v_title) NOT BETWEEN 3 AND 80 OR coalesce(p_seconds, 0) NOT BETWEEN 10 AND 60 OR jsonb_typeof(p_questions) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'share_invalid_quiz';
  END IF;
  IF jsonb_array_length(p_questions) NOT BETWEEN p_min AND 10 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    IF char_length(btrim(coalesce(v_q ->> 'body', ''))) NOT BETWEEN 1 AND 160 OR char_length(coalesce(v_q ->> 'note', '')) > 240
       OR jsonb_typeof(v_q -> 'options') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
    IF jsonb_array_length(v_q -> 'options') NOT BETWEEN 2 AND 4 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
    v_right := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      IF char_length(btrim(coalesce(v_o ->> 'body', ''))) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
      IF coalesce((v_o ->> 'correct')::boolean, false) THEN v_right := v_right + 1; END IF;
    END LOOP;
    IF v_right <> 1 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
  END LOOP;

  v_code := public._share_new_code();
  INSERT INTO public.share_quiz_table (share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_seconds, share_group_id)
  VALUES (v_code, p_owner, v_title, p_seconds, p_group) RETURNING share_quiz_id INTO v_quiz;
  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    v_qpos := v_qpos + 1;
    INSERT INTO public.share_question_table (share_quiz_id, share_question_position, share_question_body, share_question_note)
    VALUES (v_quiz, v_qpos, btrim(v_q ->> 'body'), nullif(btrim(coalesce(v_q ->> 'note', '')), '')) RETURNING share_question_id INTO v_qid;
    v_opos := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      v_opos := v_opos + 1;
      INSERT INTO public.share_option_table (share_question_id, share_option_position, share_option_body, share_option_is_correct)
      VALUES (v_qid, v_opos, btrim(v_o ->> 'body'), coalesce((v_o ->> 'correct')::boolean, false));
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('quiz_id', v_quiz, 'code', v_code);
END $function$

