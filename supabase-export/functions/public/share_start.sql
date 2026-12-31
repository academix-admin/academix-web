-- schema:   public
-- function: share_start(p_code text, p_name text, p_first jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_start(p_code text, p_name text DEFAULT NULL::text, p_first jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_guest boolean := public.is_guest();
  v_quiz public.share_quiz_table;
  v_attempt public.share_attempt_table;
  v_name text;
  v_past int;
  v_feed boolean;
  v_climb boolean;
  v_first uuid;
  v_first_option uuid;
  v_first_right boolean;
  v_first_ms int;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF v_quiz.share_quiz_owner = v_uid THEN
    RAISE EXCEPTION 'share_own_quiz';
  END IF;

  v_feed := EXISTS (SELECT 1 FROM public.feed_quiz_table WHERE share_quiz_id = v_quiz.share_quiz_id AND hidden_at IS NULL);
  v_climb := EXISTS (SELECT 1 FROM public.feed_quiz_table WHERE share_quiz_id = v_quiz.share_quiz_id AND style = 'climb');   -- [_feed_03] easy first, hard last

  SELECT * INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid
   FOR UPDATE;
  IF FOUND THEN
    IF v_attempt.share_attempt_done IS NOT NULL THEN
      RAISE EXCEPTION 'share_already_played';
    END IF;
    -- Resume where they were; the clock of the current question keeps running.
    -- _streak_03: except on a free feed quiz, where nothing is won: a question that ran out while they were away starts again, not on "Time's up".
    IF v_feed AND now() > v_attempt.share_attempt_served + make_interval(secs => greatest(0, v_quiz.share_quiz_seconds - 2)) THEN
      UPDATE public.share_attempt_table SET share_attempt_served = now() + interval '1 second' WHERE share_attempt_id = v_attempt.share_attempt_id RETURNING * INTO v_attempt;
    END IF;
  ELSE
    IF v_quiz.share_quiz_status <> 'open' THEN
      RAISE EXCEPTION 'share_closed';
    END IF;
    IF v_guest THEN
      v_name := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
      IF char_length(v_name) NOT BETWEEN 2 AND 24 OR v_name !~ '^[[:alnum:] ._''-]+$' THEN
        RAISE EXCEPTION 'share_name_invalid';
      END IF;
    ELSE
      SELECT users_username INTO v_name FROM public.users_table WHERE users_id = v_uid;
      IF v_name IS NULL THEN
        RAISE EXCEPTION 'share_sign_up_required';
      END IF;
    END IF;

    IF v_feed AND p_first IS NOT NULL THEN
      SELECT q.share_question_id, o.share_option_id, o.share_option_is_correct INTO v_first, v_first_option, v_first_right
        FROM public.share_question_table q JOIN public.share_option_table o ON o.share_question_id = q.share_question_id
       WHERE q.share_quiz_id = v_quiz.share_quiz_id AND q.share_question_id::text = p_first ->> 'q' AND o.share_option_id::text = p_first ->> 'o'
         AND (SELECT count(*) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id) > 1;
      -- No time given counts as all of it.
      v_first_ms := least(v_quiz.share_quiz_seconds * 1000, CASE WHEN p_first ->> 'ms' ~ '^[0-9]{1,7}$' THEN (p_first ->> 'ms')::int ELSE v_quiz.share_quiz_seconds * 1000 END);
    END IF;

    INSERT INTO public.share_attempt_table
      (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_served)
    VALUES (
      v_quiz.share_quiz_id, v_uid, v_name, v_guest,
      (SELECT array_agg(share_question_id ORDER BY (share_question_id = v_first) IS TRUE DESC, CASE WHEN v_climb THEN share_question_position ELSE random() END) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
      now() + interval '1 second')   -- _pace_01: the first card is up
    RETURNING * INTO v_attempt;
    UPDATE public.share_quiz_table SET share_quiz_plays = share_quiz_plays + 1 WHERE share_quiz_id = v_quiz.share_quiz_id;
    IF v_first IS NOT NULL THEN
      INSERT INTO public.share_answer_table (share_attempt_id, share_question_id, share_option_id, share_answer_right, share_answer_ms)
      VALUES (v_attempt.share_attempt_id, v_first, v_first_option, v_first_right, v_first_ms);
      UPDATE public.share_attempt_table SET share_attempt_index = 1, share_attempt_correct = v_first_right::int, share_attempt_ms = v_first_ms
       WHERE share_attempt_id = v_attempt.share_attempt_id RETURNING * INTO v_attempt;
    END IF;
    -- _hosts_01: playing a group's quiz makes you a member of the group.
    IF v_quiz.share_group_id IS NOT NULL THEN
      INSERT INTO public.share_group_member_table (share_group_id, users_id) VALUES (v_quiz.share_group_id, v_uid)
      ON CONFLICT DO NOTHING;
    END IF;
  END IF;

  v_past := floor(extract(epoch FROM now() - v_attempt.share_attempt_served) * 1000)::int;
  RETURN jsonb_build_object(
    'starts_in_ms', greatest(0, -v_past),
    'left_ms', greatest(0, v_quiz.share_quiz_seconds * 1000 - greatest(0, v_past)),
    'log', CASE WHEN v_feed THEN (SELECT coalesce(jsonb_agg(a.share_answer_right ORDER BY array_position(v_attempt.share_attempt_order, a.share_question_id)), '[]')
                                    FROM public.share_answer_table a WHERE a.share_attempt_id = v_attempt.share_attempt_id) END,
    'attempt_id', v_attempt.share_attempt_id,
    'index', v_attempt.share_attempt_index,
    'total', cardinality(v_attempt.share_attempt_order),
    'seconds', v_quiz.share_quiz_seconds,
    'served_at', v_attempt.share_attempt_served,
    'question', public._share_question_json(v_attempt));
END;
$function$

