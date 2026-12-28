BEGIN;
-- _pace_01: a breath between the questions of a feed quiz or a challenge (owner, 28 Dec 2026: "so people know that the question has
-- changed"). The next question's clock used to start the moment an answer arrived, so seeing whether it was right was paid for out of
-- the next one's time. Now it starts 2.3 s later: the longest an answer stays marked (1.5 s, time up) and the "Question 2 of 5" card
-- (0.8 s). The first question waits one second for its card. Both functions also say how long that is, and what is left on the clock
-- of a question someone comes back to.
-- The first answer counts (owner, 28 Dec 2026): someone who answered a quiz's question on its card in the feed goes on from the next
-- one instead of being asked it again. `p_first` {q, o, ms} is that answer; only for a quiz in the feed, whose answers the card
-- already holds and which can never carry a reward. For those quizzes `log` says which questions so far were right.
-- An older page sends the same two arguments as before and ignores the new fields.
DROP FUNCTION IF EXISTS public.share_start(text, text);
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

  SELECT * INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid
   FOR UPDATE;
  IF FOUND THEN
    IF v_attempt.share_attempt_done IS NOT NULL THEN
      RAISE EXCEPTION 'share_already_played';
    END IF;
    -- Resume where they were; the clock of the current question keeps running.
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
      (SELECT array_agg(share_question_id ORDER BY (share_question_id = v_first) IS TRUE DESC, random()) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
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
$function$;

CREATE OR REPLACE FUNCTION public.share_answer(p_attempt uuid, p_option uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_attempt public.share_attempt_table;
  v_quiz public.share_quiz_table;
  v_question uuid;
  v_limit_ms int;
  v_elapsed int;
  v_right boolean := false;
  v_rank int;
  v_players int;
BEGIN
  SELECT * INTO v_attempt FROM public.share_attempt_table WHERE share_attempt_id = p_attempt FOR UPDATE;
  IF NOT FOUND OR v_uid IS NULL OR v_attempt.share_attempt_player <> v_uid THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF v_attempt.share_attempt_done IS NOT NULL THEN
    RAISE EXCEPTION 'share_already_played';
  END IF;
  SELECT * INTO v_quiz FROM public.share_quiz_table WHERE share_quiz_id = v_attempt.share_quiz_id;

  v_question := v_attempt.share_attempt_order[v_attempt.share_attempt_index + 1];
  v_limit_ms := v_quiz.share_quiz_seconds * 1000;
  v_elapsed := greatest(0, floor(extract(epoch FROM now() - v_attempt.share_attempt_served) * 1000))::int;

  IF p_option IS NOT NULL THEN
    SELECT share_option_is_correct INTO v_right FROM public.share_option_table
     WHERE share_option_id = p_option AND share_question_id = v_question;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'share_bad_answer';
    END IF;
    IF v_elapsed > v_limit_ms + 3000 THEN
      v_right := false;
    END IF;
  END IF;

  INSERT INTO public.share_answer_table (share_attempt_id, share_question_id, share_option_id, share_answer_right, share_answer_ms)
  VALUES (v_attempt.share_attempt_id, v_question, p_option, v_right, least(v_elapsed, v_limit_ms));

  UPDATE public.share_attempt_table SET
    share_attempt_correct = share_attempt_correct + CASE WHEN v_right THEN 1 ELSE 0 END,
    share_attempt_ms = share_attempt_ms + least(v_elapsed, v_limit_ms),
    share_attempt_index = share_attempt_index + 1,
    share_attempt_served = now() + interval '2300 milliseconds',   -- _pace_01
    share_attempt_done = CASE WHEN share_attempt_index + 1 >= cardinality(share_attempt_order) THEN now() END
   WHERE share_attempt_id = v_attempt.share_attempt_id
  RETURNING * INTO v_attempt;

  IF v_attempt.share_attempt_done IS NULL THEN
    RETURN jsonb_build_object(
      'done', false,
      'starts_in_ms', 2300,
      'left_ms', v_limit_ms,
      'index', v_attempt.share_attempt_index,
      'total', cardinality(v_attempt.share_attempt_order),
      'served_at', v_attempt.share_attempt_served,
      'question', public._share_question_json(v_attempt));
  END IF;

  v_rank := public._share_rank(v_attempt);
  SELECT count(*) INTO v_players FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_done IS NOT NULL;

  -- Tell open leaderboards. Never let a Realtime problem fail the answer.
  BEGIN
    PERFORM realtime.send(
      jsonb_build_object('code', v_quiz.share_quiz_code, 'players', v_players),
      'leaderboard', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'done', true,
    'correct', v_attempt.share_attempt_correct,
    'total', cardinality(v_attempt.share_attempt_order),
    'ms', v_attempt.share_attempt_ms,
    'rank', v_rank,
    'players', v_players);
END;
$function$;

REVOKE ALL ON FUNCTION public.share_start(text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_start(text, text, jsonb) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
