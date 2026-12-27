-- _translate_01: translators (owner, 22 and 27 Dec 2026). Someone writes in one language, a translator puts it into the language they
-- signed up with, a reviewer who reads that language approves it, and only then do players in it see it.
--   1. content_translation_table: a translation waits here, never in the live question. Written straight into the question it would turn
--      that language's approval back to "open", and the question would leave every game in it until someone looked.
--   2. A translator picks the language they translate FROM; INTO is always their sign-up language. They are given one thing at a
--      time: names of categories and topics first (few, and everyone sees them), then questions, most played topics first.
--      Five approved translations prove the pair; before that five may wait at once, after that a daily limit.
--   3. A reviewer (their sign-up language) approves or sends back with a reason. Approving writes the language into the content:
--      the words, that language's approval, who may see it (as in the first language; without this a game in the new language
--      never picks it), and for a question who translated and who checked it, which is what pays them.
--   4. Fair play: nobody is dealt a question they translated or were shown to translate or check, and a game no longer keeps a
--      question one of its players wrote, checked or translated when another player's draw brought it in.
--   5. Pay (owner, 27 Dec 2026): in a game played in the new language the writer's share is split, 80% to the translator and 20% to
--      the question's first writer (translate_writer_share), the same total as before. The checker's share is that language's checker's.
-- A new language is a row in language_table; no code. Closed table: everything through these functions.
BEGIN;

CREATE TABLE IF NOT EXISTS public.content_translator_table (
  users_id uuid PRIMARY KEY REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  from_code text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.content_translation_table (
  translation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind text NOT NULL CHECK (kind IN ('question', 'topic', 'category')),
  content_id uuid NOT NULL,
  topics_id uuid,
  from_code text NOT NULL,
  into_code text NOT NULL CHECK (into_code <> from_code),
  users_id uuid NOT NULL REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  state text NOT NULL DEFAULT 'taken' CHECK (state IN ('taken', 'waiting', 'approved', 'refused', 'left')),
  words jsonb NOT NULL DEFAULT '{}'::jsonb,
  reason text,
  shown_to uuid[] NOT NULL DEFAULT '{}',
  checked_by uuid,
  taken_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  checked_at timestamptz
);
-- One live translation of a thing into a language.
CREATE UNIQUE INDEX IF NOT EXISTS translation_one_live ON public.content_translation_table (kind, content_id, into_code) WHERE state IN ('taken', 'waiting', 'approved');
CREATE INDEX IF NOT EXISTS translation_mine ON public.content_translation_table (users_id, state, taken_at DESC);
CREATE INDEX IF NOT EXISTS translation_queue ON public.content_translation_table (into_code, sent_at) WHERE state = 'waiting';
CREATE INDEX IF NOT EXISTS translation_topic ON public.content_translation_table (topics_id) WHERE kind = 'question';
ALTER TABLE public.content_translator_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.content_translation_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.content_translator_table, public.content_translation_table FROM PUBLIC, anon, authenticated;

-- How often a topic was played lately: what gets translated first. Counted once a day.
ALTER TABLE public.topic_count_table ADD COLUMN IF NOT EXISTS games integer NOT NULL DEFAULT 0;
CREATE INDEX IF NOT EXISTS topic_count_games ON public.topic_count_table (games DESC, topics_id);
CREATE OR REPLACE FUNCTION public._topic_games_roll() RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$
  UPDATE public.topic_count_table k SET games = x.n
    FROM (SELECT c.topics_id, count(p.pools_id)::int AS n FROM public.topic_count_table c LEFT JOIN public.pools_table p ON p.topics_id = c.topics_id GROUP BY 1) x
   WHERE x.topics_id = k.topics_id AND x.n <> k.games;
$$;
SELECT cron.schedule('topic-games', '40 2 * * *', 'SELECT public._topic_games_roll()');
SELECT public._topic_games_roll();

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('translate_prove', '5', 'Translations approved before a translator is proven; until then this many may wait at once'),
  ('translate_daily', '60', 'How many things a proven translator may be given in a day'),
  ('translate_writer_share', '20', 'Percent of the writer''s share the first writer keeps when a translation of their question is played; the translator gets the rest')
ON CONFLICT (config_key) DO NOTHING;
CREATE OR REPLACE FUNCTION public._translate_cfg(p_key text, p_default int) RETURNS int LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT config_value::int FROM public.platform_config_table WHERE config_key = p_key AND config_value ~ '^[0-9]{1,6}$'), p_default);
$$;
-- Who may see it in the new language: what the first language says.
CREATE OR REPLACE FUNCTION public._control_into(p_control jsonb, p_from text, p_into text) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE WHEN p_control ? p_into OR coalesce(p_control -> p_from, p_control -> 'en') IS NULL THEN '{}'::jsonb ELSE jsonb_build_object(p_into, coalesce(p_control -> p_from, p_control -> 'en')) END;
$$;
CREATE OR REPLACE FUNCTION public._my_language(p_user uuid) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT lower(l.language_code) FROM public.users_table u JOIN public.language_table l ON l.language_id = u.language_id WHERE u.users_id = p_user;
$$;
-- Questions these people translated, or were shown to translate or check. One topic's, or all.
CREATE OR REPLACE FUNCTION public._questions_seen(p_users uuid[], p_topic uuid) RETURNS uuid[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(array_agg(DISTINCT t.content_id), '{}') FROM public.content_translation_table t
   WHERE t.kind = 'question' AND (p_topic IS NULL OR t.topics_id = p_topic) AND (t.users_id = ANY (p_users) OR t.shown_to && p_users);
$$;

-- The caller as a translator: null when they are not one, or the role is not active.
CREATE OR REPLACE FUNCTION public._translator() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT u.users_id FROM public.users_table u JOIN public.roles_table r ON r.roles_id = u.roles_id
   WHERE u.users_id = auth.uid() AND r.roles_checker = 'Roles.translator' AND public.fetch_user_activation_status(u.users_id);
$$;
CREATE OR REPLACE FUNCTION public._translator_proven(p_user uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  -- Enough approved, and most of the latest twenty.
  SELECT count(*) FILTER (WHERE state = 'approved') >= public._translate_cfg('translate_prove', 5) AND
         (SELECT count(*) FILTER (WHERE l.state = 'approved') * 10 >= count(*) * 7 FROM (SELECT state FROM public.content_translation_table WHERE users_id = p_user AND state IN ('approved', 'refused') ORDER BY checked_at DESC LIMIT 20) l)
    FROM public.content_translation_table WHERE users_id = p_user;
$$;

-- What a thing says in its first language, and (for a question) its answers. Never which answer is right.
CREATE OR REPLACE FUNCTION public._translation_source(p_kind text, p_id uuid, p_from text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_kind
    WHEN 'question' THEN (SELECT jsonb_build_object('text', q.questions_identity ->> p_from, 'why', nullif(btrim(coalesce(q.questions_explanation ->> p_from, '')), ''), 'image', q.questions_image,
        'in', (SELECT coalesce(t.topics_identity ->> p_from, t.topics_identity ->> 'en') FROM public.topics_table t WHERE t.topics_id = q.topics_id),
        'options', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', o.options_id, 'text', coalesce(o.options_identity ->> p_from, o.options_identity ->> 'en', '')) ORDER BY o.options_created_at, o.options_id), '[]'::jsonb)
                      FROM public.options_table o WHERE o.questions_id = q.questions_id
                       AND coalesce(o.options_identity ->> p_from, o.options_identity ->> 'en', '') ~ '[[:alpha:]]'))   -- a number is the same in every language
      FROM public.questions_table q WHERE q.questions_id = p_id)
    WHEN 'topic' THEN (SELECT jsonb_build_object('text', t.topics_identity ->> p_from, 'image', t.topics_image, 'options', '[]'::jsonb,
        'in', (SELECT coalesce(c.topic_category_identity ->> p_from, c.topic_category_identity ->> 'en') FROM public.topic_category_table c WHERE c.topic_category_id = t.topic_category_id))
      FROM public.topics_table t WHERE t.topics_id = p_id)
    ELSE (SELECT jsonb_build_object('text', c.topic_category_identity ->> p_from, 'image', c.topic_category_image, 'options', '[]'::jsonb) FROM public.topic_category_table c WHERE c.topic_category_id = p_id)
  END;
$$;
-- Still worth translating: approved in the first language, seen by the public, open to that language, and not in it yet.
CREATE OR REPLACE FUNCTION public._translation_open(p_kind text, p_id uuid, p_from text, p_into text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions' AS $$
  SELECT CASE p_kind
    WHEN 'question' THEN EXISTS (SELECT 1 FROM questions_table q WHERE q.questions_id = p_id AND q.approval_status ->> p_from = 'Approval.approved' AND q.questions_identity ? p_from AND NOT q.questions_identity ? p_into
        AND q.questions_visible AND q.visibility = 'public' AND q.questions_pulled_at IS NULL AND q.questions_suspended_at IS NULL AND (SELECT value FROM decontrol(q.language_control, p_into, p_from)) IS DISTINCT FROM false)
    WHEN 'topic' THEN EXISTS (SELECT 1 FROM topics_table t WHERE t.topics_id = p_id AND t.approval_status ->> p_from = 'Approval.approved' AND t.topics_identity ? p_from AND NOT t.topics_identity ? p_into AND t.topics_visible)
    ELSE EXISTS (SELECT 1 FROM topic_category_table c WHERE c.topic_category_id = p_id AND c.approval_status ->> p_from = 'Approval.approved' AND c.topic_category_identity ? p_from AND NOT c.topic_category_identity ? p_into AND c.topic_category_visible)
  END;
$$;
CREATE OR REPLACE FUNCTION public._translation_card(p_id uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT jsonb_build_object('translation_id', t.translation_id, 'kind', t.kind, 'from', t.from_code, 'into', t.into_code, 'state', t.state, 'reason', t.reason, 'words', t.words)
         || jsonb_build_object('source', public._translation_source(t.kind, t.content_id, t.from_code),
              'from_name', (SELECT coalesce(l.language_identity ->> t.into_code, l.language_identity ->> 'en') FROM public.language_table l WHERE lower(l.language_code) = t.from_code LIMIT 1),
              'into_name', (SELECT coalesce(l.language_identity ->> t.into_code, l.language_identity ->> 'en') FROM public.language_table l WHERE lower(l.language_code) = t.into_code LIMIT 1))
    FROM public.content_translation_table t WHERE t.translation_id = p_id;
$$;

CREATE OR REPLACE FUNCTION public.translate_home(p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions' AS $$
DECLARE v_me uuid := public._translator(); v_into text; v_from text; v_proven boolean; v_waiting int; v_today int; v_limit int;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  v_into := public._my_language(v_me);
  SELECT from_code INTO v_from FROM content_translator_table WHERE users_id = v_me;
  IF v_from = v_into THEN v_from := NULL; END IF;
  v_proven := public._translator_proven(v_me);
  SELECT count(*) FILTER (WHERE state = 'waiting'), count(*) FILTER (WHERE taken_at > now() - interval '1 day') INTO v_waiting, v_today FROM content_translation_table WHERE users_id = v_me;
  v_limit := public._translate_cfg('translate_daily', 60);
  RETURN jsonb_build_object('status', 'Translate.ok', 'writer_share', LEAST(public._translate_cfg('translate_writer_share', 20), 100), 'from', v_from, 'into', v_into, 'proven', v_proven, 'prove', public._translate_cfg('translate_prove', 5),
    'approved', (SELECT count(*) FROM content_translation_table WHERE users_id = v_me AND state = 'approved'), 'waiting', v_waiting, 'left_today', GREATEST(v_limit - v_today, 0),
    'back', (SELECT coalesce(jsonb_agg(jsonb_build_object('translation_id', b.translation_id, 'kind', b.kind, 'reason', b.reason, 'text', public._translation_source(b.kind, b.content_id, b.from_code) ->> 'text') ORDER BY b.checked_at DESC), '[]'::jsonb)
               FROM (SELECT * FROM content_translation_table t WHERE t.users_id = v_me AND t.state = 'refused' AND t.into_code = v_into AND public._translation_open(t.kind, t.content_id, t.from_code, t.into_code)
                       AND NOT EXISTS (SELECT 1 FROM content_translation_table o WHERE o.kind = t.kind AND o.content_id = t.content_id AND o.into_code = t.into_code AND o.state IN ('taken', 'waiting', 'approved'))
                     ORDER BY t.checked_at DESC LIMIT 20) b),
    'languages', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', lower(l.language_code), 'name', (SELECT translation FROM translate(l.language_identity, p_locale))) ORDER BY l.language_code), '[]'::jsonb)
                    FROM language_table l WHERE l.language_visible));
END $$;

CREATE OR REPLACE FUNCTION public.translate_set_from(p_code text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_me uuid := public._translator(); v_code text := lower(btrim(coalesce(p_code, '')));
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  IF v_code = public._my_language(v_me) OR NOT EXISTS (SELECT 1 FROM public.language_table WHERE lower(language_code) = v_code AND language_visible) THEN RETURN jsonb_build_object('status', 'Translate.bad_language'); END IF;
  INSERT INTO public.content_translator_table (users_id, from_code) VALUES (v_me, v_code) ON CONFLICT (users_id) DO UPDATE SET from_code = excluded.from_code, updated_at = now();
  UPDATE public.content_translation_table SET state = 'left' WHERE users_id = v_me AND state = 'taken' AND from_code <> v_code;
  RETURN jsonb_build_object('status', 'Translate.saved', 'from', v_code);
END $$;

-- The next thing to translate: the one already in hand, else a new one. p_skip gives the one in hand back.
CREATE OR REPLACE FUNCTION public.translate_next(p_skip uuid DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions' AS $$
DECLARE v_me uuid := public._translator(); v_into text; v_from text; v_id uuid; v_kind text; v_content uuid; v_topic uuid; v_try int; v_waiting int; v_today int;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('translate:' || v_me, 0));
  v_into := public._my_language(v_me);
  SELECT from_code INTO v_from FROM content_translator_table WHERE users_id = v_me;
  IF v_from IS NULL OR v_into IS NULL OR v_from = v_into THEN RETURN jsonb_build_object('status', 'Translate.pick_language'); END IF;
  IF p_skip IS NOT NULL THEN UPDATE content_translation_table SET state = 'left' WHERE translation_id = p_skip AND users_id = v_me AND state = 'taken'; END IF;
  -- Not touched for an hour: somebody else may have it.
  UPDATE content_translation_table SET state = 'left' WHERE state = 'taken' AND users_id <> v_me AND into_code = v_into AND taken_at < now() - interval '1 hour';
  SELECT translation_id INTO v_id FROM content_translation_table WHERE users_id = v_me AND state = 'taken' AND into_code = v_into AND from_code = v_from AND public._translation_open(kind, content_id, from_code, into_code) ORDER BY taken_at DESC LIMIT 1;
  IF v_id IS NOT NULL THEN RETURN jsonb_build_object('status', 'Translate.next', 'item', public._translation_card(v_id)); END IF;

  SELECT count(*) FILTER (WHERE state = 'waiting'), count(*) FILTER (WHERE taken_at > now() - interval '1 day') INTO v_waiting, v_today FROM content_translation_table WHERE users_id = v_me;
  IF NOT public._translator_proven(v_me) AND v_waiting >= public._translate_cfg('translate_prove', 5) THEN RETURN jsonb_build_object('status', 'Translate.wait_for_check'); END IF;
  IF v_today >= public._translate_cfg('translate_daily', 60) THEN RETURN jsonb_build_object('status', 'Translate.enough_today'); END IF;

  FOR v_try IN 1..6 LOOP
    v_content := NULL;
    SELECT 'category', c.topic_category_id, NULL::uuid INTO v_kind, v_content, v_topic FROM topic_category_table c
     WHERE NOT c.topic_category_identity ? v_into AND public._translation_open('category', c.topic_category_id, v_from, v_into)
       AND NOT EXISTS (SELECT 1 FROM content_translation_table t WHERE t.kind = 'category' AND t.content_id = c.topic_category_id AND t.into_code = v_into AND (t.users_id = v_me OR t.state IN ('taken', 'waiting', 'approved')))
     ORDER BY random() LIMIT 1;
    IF v_content IS NULL THEN
      SELECT 'topic', x.topics_id, NULL::uuid INTO v_kind, v_content, v_topic FROM (
        SELECT t0.topics_id FROM topics_table t0 LEFT JOIN topic_count_table k ON k.topics_id = t0.topics_id
         WHERE NOT t0.topics_identity ? v_into AND public._translation_open('topic', t0.topics_id, v_from, v_into)
           AND NOT EXISTS (SELECT 1 FROM content_translation_table t WHERE t.kind = 'topic' AND t.content_id = t0.topics_id AND t.into_code = v_into AND (t.users_id = v_me OR t.state IN ('taken', 'waiting', 'approved')))
         ORDER BY k.games DESC NULLS LAST LIMIT 10) x ORDER BY random() LIMIT 1;
    END IF;
    IF v_content IS NULL THEN
      -- Most played topics first; a few at once, so two people rarely reach for the same one.
      SELECT 'question', x.questions_id, x.topics_id INTO v_kind, v_content, v_topic FROM (
        SELECT q.questions_id, q.topics_id FROM topic_count_table k JOIN questions_table q ON q.topics_id = k.topics_id
         WHERE NOT q.questions_identity ? v_into AND public._translation_open('question', q.questions_id, v_from, v_into)
           AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) m WHERE m.value = v_me::text)
           AND NOT EXISTS (SELECT 1 FROM content_translation_table t WHERE t.kind = 'question' AND t.content_id = q.questions_id AND t.into_code = v_into AND (t.users_id = v_me OR t.state IN ('taken', 'waiting', 'approved')))
         ORDER BY k.games DESC, k.topics_id LIMIT 20) x ORDER BY random() LIMIT 1;
    END IF;
    IF v_content IS NULL THEN RETURN jsonb_build_object('status', 'Translate.none'); END IF;
    INSERT INTO content_translation_table (kind, content_id, topics_id, from_code, into_code, users_id) VALUES (v_kind, v_content, v_topic, v_from, v_into, v_me)
    ON CONFLICT (kind, content_id, into_code) WHERE state IN ('taken', 'waiting', 'approved') DO NOTHING RETURNING translation_id INTO v_id;
    IF v_id IS NOT NULL THEN RETURN jsonb_build_object('status', 'Translate.next', 'item', public._translation_card(v_id)); END IF;
  END LOOP;
  RETURN jsonb_build_object('status', 'Translate.busy');
END $$;

-- Take one that was sent back again, with what was written and why it came back.
CREATE OR REPLACE FUNCTION public.translate_fix(p_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_me uuid := public._translator(); v public.content_translation_table;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  SELECT * INTO v FROM public.content_translation_table WHERE translation_id = p_id AND users_id = v_me AND state IN ('refused', 'taken') FOR UPDATE;
  IF NOT FOUND OR NOT public._translation_open(v.kind, v.content_id, v.from_code, v.into_code) THEN RETURN jsonb_build_object('status', 'Translate.gone'); END IF;
  BEGIN
    UPDATE public.content_translation_table SET state = 'taken', taken_at = now() WHERE translation_id = p_id;
  EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Translate.gone');
  END;
  RETURN jsonb_build_object('status', 'Translate.next', 'item', public._translation_card(p_id));
END $$;

-- p_words: {"text": "...", "why": "...", "options": {"<id>": "..."}}
CREATE OR REPLACE FUNCTION public.translate_save(p_id uuid, p_words jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_me uuid := public._translator(); v public.content_translation_table; s jsonb; v_text text; v_why text; o jsonb; v_opt text; v_options jsonb := '{}'::jsonb;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_translator'); END IF;
  SELECT * INTO v FROM public.content_translation_table WHERE translation_id = p_id AND users_id = v_me FOR UPDATE;
  IF NOT FOUND OR v.state NOT IN ('taken', 'left') OR NOT public._translation_open(v.kind, v.content_id, v.from_code, v.into_code) THEN RETURN jsonb_build_object('status', 'Translate.gone'); END IF;
  s := public._translation_source(v.kind, v.content_id, v.from_code);
  v_text := btrim(regexp_replace(coalesce(p_words ->> 'text', ''), '\s+', ' ', 'g')); v_why := btrim(regexp_replace(coalesce(p_words ->> 'why', ''), '\s+', ' ', 'g'));
  IF length(v_text) < 1 OR length(v_text) > (CASE WHEN v.kind = 'question' THEN 600 ELSE 80 END) THEN RETURN jsonb_build_object('status', 'Translate.missing', 'part', 'text'); END IF;
  -- A name can be the same in two languages; a question cannot.
  IF v.kind = 'question' AND lower(v_text) = lower(btrim(s ->> 'text')) THEN RETURN jsonb_build_object('status', 'Translate.same'); END IF;
  FOR o IN SELECT * FROM jsonb_array_elements(s -> 'options') LOOP
    v_opt := btrim(regexp_replace(coalesce(p_words -> 'options' ->> (o ->> 'id'), ''), '\s+', ' ', 'g'));
    IF length(v_opt) < 1 OR length(v_opt) > 200 THEN RETURN jsonb_build_object('status', 'Translate.missing', 'part', 'options'); END IF;
    IF EXISTS (SELECT 1 FROM jsonb_each_text(v_options) e WHERE lower(e.value) = lower(v_opt)) THEN RETURN jsonb_build_object('status', 'Translate.twice'); END IF;
    v_options := v_options || jsonb_build_object(o ->> 'id', v_opt);
  END LOOP;
  IF s ->> 'why' IS NOT NULL AND (length(v_why) < 10 OR length(v_why) > 400) THEN RETURN jsonb_build_object('status', 'Translate.missing', 'part', 'why'); END IF;
  BEGIN
    UPDATE public.content_translation_table SET state = 'waiting', sent_at = now(), reason = NULL, checked_by = NULL, checked_at = NULL,
           words = jsonb_build_object('text', v_text, 'options', v_options) || CASE WHEN s ->> 'why' IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('why', v_why) END
     WHERE translation_id = p_id;
  EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Translate.gone');   -- left too long, and someone else has it
  END;
  RETURN jsonb_build_object('status', 'Translate.sent');
END $$;

-- ── The reviewer's side ──
CREATE OR REPLACE FUNCTION public._translation_checker() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT u.users_id FROM public.users_table u JOIN public.roles_table r ON r.roles_id = u.roles_id
   WHERE u.users_id = auth.uid() AND r.roles_checker IN ('Roles.reviewer', 'Roles.academix_reviewer') AND public.fetch_user_activation_status(u.users_id);
$$;
CREATE OR REPLACE FUNCTION public.translate_check_next(p_skip uuid DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_me uuid := public._translation_checker(); v_into text; v_id uuid; v_n int;
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_checker'); END IF;
  v_into := public._my_language(v_me);
  SELECT count(*) INTO v_n FROM public.content_translation_table WHERE state = 'waiting' AND into_code = v_into AND users_id <> v_me;
  -- Oldest first; from a few, so two checkers rarely open the same one. Skipped now, it comes round again later.
  SELECT x.translation_id INTO v_id FROM (SELECT translation_id FROM public.content_translation_table WHERE state = 'waiting' AND into_code = v_into AND users_id <> v_me AND translation_id IS DISTINCT FROM p_skip ORDER BY sent_at LIMIT 10) x ORDER BY random() LIMIT 1;
  IF v_id IS NULL THEN RETURN jsonb_build_object('status', 'Translate.none', 'waiting', v_n); END IF;
  UPDATE public.content_translation_table SET shown_to = shown_to || v_me WHERE translation_id = v_id AND NOT v_me = ANY (shown_to);
  RETURN jsonb_build_object('status', 'Translate.next', 'waiting', v_n, 'item', public._translation_card(v_id));
END $$;

CREATE OR REPLACE FUNCTION public.translate_decide(p_id uuid, p_ok boolean, p_reason text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_me uuid := public._translation_checker(); v public.content_translation_table; v_reason text := btrim(coalesce(p_reason, ''));
BEGIN
  IF v_me IS NULL THEN RETURN jsonb_build_object('status', 'Translate.not_checker'); END IF;
  SELECT * INTO v FROM public.content_translation_table WHERE translation_id = p_id FOR UPDATE;
  IF NOT FOUND OR v.users_id = v_me OR v.into_code IS DISTINCT FROM public._my_language(v_me) OR NOT v_me = ANY (v.shown_to) THEN RETURN jsonb_build_object('status', 'Translate.not_yours'); END IF;
  IF v.state <> 'waiting' THEN RETURN jsonb_build_object('status', 'Translate.done'); END IF;
  IF NOT coalesce(p_ok, false) THEN
    IF length(v_reason) < 3 OR length(v_reason) > 200 THEN RETURN jsonb_build_object('status', 'Translate.reason'); END IF;
    UPDATE public.content_translation_table SET state = 'refused', reason = v_reason, checked_by = v_me, checked_at = now() WHERE translation_id = p_id;
    RETURN jsonb_build_object('status', 'Translate.refused');
  END IF;
  -- The content is locked before it is looked at, so what is approved is what is written.
  IF v.kind = 'question' THEN PERFORM 1 FROM public.questions_table WHERE questions_id = v.content_id FOR UPDATE;
  ELSIF v.kind = 'topic' THEN PERFORM 1 FROM public.topics_table WHERE topics_id = v.content_id FOR UPDATE;
  ELSE PERFORM 1 FROM public.topic_category_table WHERE topic_category_id = v.content_id FOR UPDATE; END IF;
  IF NOT public._translation_open(v.kind, v.content_id, v.from_code, v.into_code) THEN
    UPDATE public.content_translation_table SET state = 'left' WHERE translation_id = p_id;
    RETURN jsonb_build_object('status', 'Translate.gone');
  END IF;
  IF v.kind = 'question' THEN
    -- Every answer: the translated words, or (a number) as it was.
    UPDATE public.options_table o SET options_identity = o.options_identity || jsonb_build_object(v.into_code, coalesce(v.words -> 'options' ->> o.options_id::text, o.options_identity ->> v.from_code, o.options_identity ->> 'en', ''))
     WHERE o.questions_id = v.content_id;
    UPDATE public.questions_table q SET questions_identity = q.questions_identity || jsonb_build_object(v.into_code, v.words ->> 'text'),
           questions_created_by = q.questions_created_by || jsonb_build_object(v.into_code, v.users_id), questions_reviewed_by = coalesce(q.questions_reviewed_by, '{}'::jsonb) || jsonb_build_object(v.into_code, v_me),
           approval_status = q.approval_status || jsonb_build_object(v.into_code, 'Approval.approved'),
           questions_explanation = q.questions_explanation || CASE WHEN v.words ? 'why' THEN jsonb_build_object(v.into_code, v.words ->> 'why') ELSE '{}'::jsonb END,
           age_control = q.age_control || public._control_into(q.age_control, v.from_code, v.into_code), country_control = q.country_control || public._control_into(q.country_control, v.from_code, v.into_code), gender_control = q.gender_control || public._control_into(q.gender_control, v.from_code, v.into_code), language_control = q.language_control || public._control_into(q.language_control, v.from_code, v.into_code), questions_updated_at = now()
     WHERE q.questions_id = v.content_id;
  -- A topic or category keeps its maker: only its name and that language's approval are added.
  ELSIF v.kind = 'topic' THEN
    UPDATE public.topics_table SET topics_identity = topics_identity || jsonb_build_object(v.into_code, v.words ->> 'text'), approval_status = approval_status || jsonb_build_object(v.into_code, 'Approval.approved'),
           age_control = age_control || public._control_into(age_control, v.from_code, v.into_code), country_control = country_control || public._control_into(country_control, v.from_code, v.into_code), gender_control = gender_control || public._control_into(gender_control, v.from_code, v.into_code), language_control = language_control || public._control_into(language_control, v.from_code, v.into_code) WHERE topics_id = v.content_id;
  ELSE
    UPDATE public.topic_category_table SET topic_category_identity = topic_category_identity || jsonb_build_object(v.into_code, v.words ->> 'text'), approval_status = approval_status || jsonb_build_object(v.into_code, 'Approval.approved'),
           age_control = age_control || public._control_into(age_control, v.from_code, v.into_code), country_control = country_control || public._control_into(country_control, v.from_code, v.into_code), gender_control = gender_control || public._control_into(gender_control, v.from_code, v.into_code), language_control = language_control || public._control_into(language_control, v.from_code, v.into_code) WHERE topic_category_id = v.content_id;
  END IF;
  UPDATE public.content_translation_table SET state = 'approved', reason = NULL, checked_by = v_me, checked_at = now() WHERE translation_id = p_id;
  RETURN jsonb_build_object('status', 'Translate.approved');
END $$;

-- ── Who may be dealt what ──
CREATE OR REPLACE FUNCTION public.get_accepted_questions(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_age text, p_gender text, p_status text DEFAULT 'Approval.approved'::text, p_visible boolean DEFAULT true, p_tracker_status text DEFAULT 'Question.completed'::text)
 RETURNS SETOF questions_table
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN QUERY
    SELECT qt.*
    FROM questions_table qt
 
    -- Materialize all translate()/decontrol() calls once per row
    -- using LATERAL. Each fires exactly once regardless of how many
    -- conditions reference the result.
    CROSS JOIN LATERAL (
        SELECT translation AS identity_translation
        FROM translate(qt.questions_identity, p_locale)
    ) tr_identity
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS creator_id
        FROM translate(qt.questions_created_by, p_locale)
    ) tr_creator
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS reviewer_id
        FROM translate(qt.questions_reviewed_by, p_locale)
    ) tr_reviewer
    CROSS JOIN LATERAL (
        SELECT translation AS status_translation
        FROM translate(qt.approval_status, p_locale)
    ) tr_status
    CROSS JOIN LATERAL (
        SELECT value AS lang_ok
        FROM decontrol(qt.language_control, p_locale, p_locale)
    ) dc_lang
    CROSS JOIN LATERAL (
        SELECT value AS country_ok
        FROM decontrol(qt.country_control, p_country, p_locale)
    ) dc_country
    CROSS JOIN LATERAL (
        SELECT value AS gender_ok
        FROM decontrol(qt.gender_control, p_gender, p_locale)
    ) dc_gender
    CROSS JOIN LATERAL (
        SELECT value AS age_ok
        FROM decontrol(qt.age_control, p_age, p_locale)
    ) dc_age
 
    WHERE
        -- Index-friendly filter first — eliminates most rows before
        -- the lateral joins even execute for those rows.
        qt.topics_id       = p_topic_id
        AND qt.questions_visible = p_visible
        -- _quiz_04p: a practice question never goes into a paid game.
        AND qt.questions_bank = 'paid'
        -- _trust_02: not while paused by reports, never once pulled.
        AND qt.questions_suspended_at IS NULL
        AND qt.questions_pulled_at IS NULL
 
        -- Now filter on the pre-materialized values
        AND tr_identity.identity_translation IS NOT NULL
        AND tr_creator.creator_id  <> p_user_id
        AND tr_reviewer.reviewer_id <> p_user_id
        -- _translate_01: nor one they translated, or were shown to translate or check, in any language.
        AND NOT (qt.questions_id = ANY ((SELECT public._questions_seen(ARRAY[p_user_id], p_topic_id))::uuid[]))
        AND dc_lang.lang_ok       = true
        AND dc_country.country_ok = true
        AND dc_gender.gender_ok   = true
        AND dc_age.age_ok         = true
        AND tr_status.status_translation = p_status
 
        -- Tracker exclusion: user has not already completed this question
        AND NOT EXISTS (
            SELECT 1
            FROM question_tracker_table qtt
            JOIN pools_question_table pqt
                ON pqt.pools_question_id = qtt.pools_question_id
            WHERE pqt.questions_id                          = qt.questions_id
              AND qtt.users_id                              = p_user_id
              AND qtt.question_tracker_question_status      = p_tracker_status
        );
END;
$function$;

CREATE OR REPLACE FUNCTION public.prepare_pools_questions(p_pool_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    question_count     INT;
    total_users        INT;
    selected_questions UUID[];
    fallback_questions UUID[];
    fair_question_ids  UUID[];  -- tracks which questions_ids were selected as fair
                                -- so fallback can exclude them without a CTE reference
BEGIN
    -- ── Lock the pool row first ───────────────────────────────────────────────
    -- Prevents two concurrent update_pool_status invocations from running
    -- prepare_pools_questions simultaneously and producing conflicting deletes.
    PERFORM 1 FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;

    -- ── Step 1: Get required question count ───────────────────────────────────
    SELECT COALESCE(ct.challenge_question_count, 0)
    INTO question_count
    FROM pools_table pt
    LEFT JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id
    WHERE pt.pools_id = p_pool_id;

    IF question_count <= 0 THEN
        RAISE WARNING 'prepare_pools_questions: question_count is 0 for pool %', p_pool_id;
        RETURN FALSE;
    END IF;

    -- ── _translate_01: a question one of the players wrote, checked or translated (in any language) does not stay, whoever's draw
    -- brought it in. Only when a game would be left short does one stay, and that is written to the log.
    DECLARE
        known UUID[]; spare INT;
    BEGIN
        SELECT COALESCE(array_agg(DISTINCT pqt.questions_id), '{}') INTO known
          FROM pools_question_table pqt
          JOIN questions_table qt ON qt.questions_id = pqt.questions_id
          JOIN pools_members_table m ON m.pools_id = pqt.pools_id
         WHERE pqt.pools_id = p_pool_id
           AND (EXISTS (SELECT 1 FROM jsonb_each_text(qt.questions_created_by) x WHERE x.value = m.users_id::text)
             OR EXISTS (SELECT 1 FROM jsonb_each_text(qt.questions_reviewed_by) x WHERE x.value = m.users_id::text));
        known := known || public._questions_seen((SELECT array_agg(users_id) FROM pools_members_table WHERE pools_id = p_pool_id), (SELECT topics_id FROM pools_table WHERE pools_id = p_pool_id));
        IF cardinality(known) > 0 THEN
            SELECT question_count - COUNT(DISTINCT questions_id) INTO spare FROM pools_question_table WHERE pools_id = p_pool_id AND NOT (questions_id = ANY (known));
            IF spare > 0 THEN
                RAISE WARNING 'prepare_pools_questions: pool % keeps % question(s) a player has seen', p_pool_id, spare;
                known := ARRAY(SELECT k FROM (SELECT DISTINCT unnest(known) AS k) z JOIN pools_question_table p ON p.pools_id = p_pool_id AND p.questions_id = z.k GROUP BY k ORDER BY RANDOM() OFFSET spare);
            END IF;
            DELETE FROM pools_question_table WHERE pools_id = p_pool_id AND questions_id = ANY (known);
        END IF;
    END;

    -- ── Step 2: Get total distinct users who contributed questions ────────────
    SELECT COUNT(DISTINCT users_id)
    INTO total_users
    FROM pools_question_table
    WHERE pools_id = p_pool_id;

    IF total_users = 0 THEN
        RAISE WARNING 'prepare_pools_questions: no user contributions found for pool %', p_pool_id;
        RETURN FALSE;
    END IF;

    -- ── Step 3: Select fair questions (seen by >= 40% of users) ──────────────
    -- DISTINCT ON (questions_id) picks one pools_question_id per unique
    -- question. ORDER BY questions_id, RANDOM() is intentional — it
    -- randomises which specific row is kept when multiple users submitted
    -- the same question, giving variety in whose version is used.
    WITH user_contributions AS (
        SELECT
            questions_id,
            COUNT(DISTINCT users_id) AS contrib_count
        FROM pools_question_table
        WHERE pools_id = p_pool_id
        GROUP BY questions_id
    ),
    fair_candidates AS (
        SELECT DISTINCT ON (pqt.questions_id)
            pqt.questions_id,
            pqt.pools_question_id
        FROM pools_question_table pqt
        JOIN user_contributions uc ON uc.questions_id = pqt.questions_id
        WHERE pqt.pools_id = p_pool_id
          AND uc.contrib_count >= GREATEST(1, total_users * 0.4)
        ORDER BY pqt.questions_id, RANDOM()
    )
    SELECT
        ARRAY_AGG(pools_question_id ORDER BY RANDOM()),  -- final shuffle
        ARRAY_AGG(questions_id)                           -- track which q_ids used
    INTO selected_questions, fair_question_ids
    FROM (
        SELECT pools_question_id, questions_id
        FROM fair_candidates
        LIMIT question_count
    ) sub;

    -- ── Step 4: Fallback — fill remaining slots with any other questions ──────
    -- Only runs if fair questions were insufficient.
    -- Uses fair_question_ids (a plain variable) to exclude already-selected
    -- questions — avoids the CTE-out-of-scope bug where referencing
    -- fair_questions in a separate SQL statement throws "relation does not exist".
    IF COALESCE(array_length(selected_questions, 1), 0) < question_count THEN

        WITH fallback_candidates AS (
            SELECT DISTINCT ON (pqt.questions_id)
                pqt.questions_id,
                pqt.pools_question_id
            FROM pools_question_table pqt
            WHERE pqt.pools_id = p_pool_id
              -- Exclude questions already selected as fair.
              -- = ANY() is safe with NULLs; NOT IN() is not.
              AND NOT (pqt.questions_id = ANY(COALESCE(fair_question_ids, '{}')))
            ORDER BY pqt.questions_id, RANDOM()
        )
        SELECT ARRAY_AGG(pools_question_id ORDER BY RANDOM())
        INTO fallback_questions
        FROM (
            SELECT pools_question_id
            FROM fallback_candidates
            LIMIT question_count - COALESCE(array_length(selected_questions, 1), 0)
        ) sub;

        -- Merge fair + fallback and trim to exact size
        selected_questions := (
            SELECT ARRAY(
                SELECT q
                FROM UNNEST(
                    COALESCE(selected_questions, '{}') ||
                    COALESCE(fallback_questions,  '{}')
                ) AS q
                WHERE q IS NOT NULL   -- guard against NULL elements in concat
                LIMIT question_count
            )
        );

    END IF;

    -- ── Step 5: Final check and cleanup ──────────────────────────────────────
    IF COALESCE(array_length(selected_questions, 1), 0) < question_count THEN
        RAISE WARNING 'prepare_pools_questions: only found % of % questions for pool %',
            COALESCE(array_length(selected_questions, 1), 0), question_count, p_pool_id;
        RETURN FALSE;
    END IF;

    -- Delete all rows not in the selected set.
    -- Uses = ANY() instead of NOT IN() — safe when selected_questions
    -- contains NULLs (ANY handles them correctly, NOT IN does not).
    DELETE FROM pools_question_table
    WHERE pools_id          = p_pool_id
      AND NOT (pools_question_id = ANY(selected_questions));

    RETURN TRUE;

EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'prepare_pools_questions error for pool %: %', p_pool_id, SQLERRM;
    RETURN FALSE;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_role_dashboard(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id            uuid;
  v_level              int;
  v_checker            text;
  v_can_contribute     boolean;
  v_can_create_private boolean;
  v_can_review         boolean;
  v_cats               int := 0;
  v_topics             int := 0;
  v_questions          int := 0;
  v_pending            int := 0;
  v_approved           int := 0;
  v_review_queue       int := 0;
  v_reviewed           int := 0;
  v_translations       int := 0;
BEGIN
  -- [gate] server-authoritative identity (never client-sent), via gate_check.
  SELECT users_id INTO v_user_id FROM public.gate_check(NULL, p_locale);
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING errcode = '28000';
  END IF;

  SELECT rt.roles_level,
         rt.roles_checker,
         COALESCE(rt.roles_level >= 2, false),
         COALESCE(rt.roles_is_personal_entry, false),
         COALESCE(rt.roles_checker IN ('Roles.reviewer', 'Roles.academix_reviewer'), false)
    INTO v_level, v_checker, v_can_contribute, v_can_create_private, v_can_review
  FROM users_table ut
  JOIN roles_table rt ON rt.roles_id = ut.roles_id
  WHERE ut.users_id = v_user_id;

  -- authored counts (my uuid is a value in the *_created_by jsonb, any language key)
  SELECT COUNT(*) INTO v_cats FROM topic_category_table t
    WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = v_user_id::text);
  SELECT COUNT(*) INTO v_topics FROM topics_table t
    WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = v_user_id::text);
  SELECT COUNT(*) INTO v_questions FROM questions_table t
    WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = v_user_id::text);

  -- pending / approved across my authored content (approval is a canonical Approval.* enum)
  SELECT
    COUNT(*) FILTER (WHERE approv IN ('Approval.open', 'Approval.reserved', 'Approval.evaluate')),
    COUNT(*) FILTER (WHERE approv = 'Approval.approved')
  INTO v_pending, v_approved
  FROM (
    SELECT (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1) AS approv
      FROM topic_category_table t
      WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = v_user_id::text)
    UNION ALL
    SELECT (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1)
      FROM topics_table t
      WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = v_user_id::text)
    UNION ALL
    SELECT (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1)
      FROM questions_table t
      WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = v_user_id::text)
  ) mine;

  -- reviewer stats: queue = content awaiting review I did NOT author; reviewed = content I reviewed
  IF v_can_review THEN
    SELECT
      COUNT(*) FILTER (WHERE approv IN ('Approval.open', 'Approval.reserved', 'Approval.evaluate') AND NOT mine),
      COUNT(*) FILTER (WHERE reviewed_me)
    INTO v_review_queue, v_reviewed
    FROM (
      SELECT
        (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1) AS approv,
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = v_user_id::text) AS mine,
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_reviewed_by) je WHERE je.value = v_user_id::text) AS reviewed_me
        FROM topic_category_table t
      UNION ALL
      SELECT
        (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = v_user_id::text),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_reviewed_by) je WHERE je.value = v_user_id::text)
        FROM topics_table t
      UNION ALL
      SELECT
        (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = v_user_id::text),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_reviewed_by) je WHERE je.value = v_user_id::text)
        FROM questions_table t
    ) allc;
  END IF;

  -- _translate_01: translations into their language waiting for a checker.
  IF v_can_review THEN
    SELECT count(*) INTO v_translations FROM public.content_translation_table t
     WHERE t.state = 'waiting' AND t.into_code = public._my_language(v_user_id) AND t.users_id <> v_user_id;
  END IF;

  RETURN jsonb_build_object(
    'translations_waiting',     v_translations,
    'roles_level',              v_level,
    'roles_checker',            v_checker,
    'roles_can_contribute',     v_can_contribute,
    'roles_can_create_private', v_can_create_private,
    'roles_can_review',         v_can_review,
    'categories_authored',      v_cats,
    'topics_authored',          v_topics,
    'questions_authored',       v_questions,
    'content_authored',         v_cats + v_topics + v_questions,
    'pending_approval',         v_pending,
    'approved',                 v_approved,
    'review_queue',             v_review_queue,
    'reviewed',                 v_reviewed
  );
END;
$function$;

-- ── Pay ──
-- Parts of creator_amount: what they earned as a translator, and as the first writer of a question someone else translated.
ALTER TABLE public.contributor_earning_table ADD COLUMN IF NOT EXISTS translator_amount numeric, ADD COLUMN IF NOT EXISTS writer_amount numeric;
-- Who first wrote a question that is played in a language it was translated into. Null when it was written in that language, or by
-- the same person. A translation of a translation leads back to the first.
CREATE OR REPLACE FUNCTION public._question_writer(p_question uuid, p_created_by jsonb, p_locale text) RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  WITH RECURSIVE way(code, n) AS (
    SELECT p_locale, 0
    UNION ALL
    SELECT t.from_code, w.n + 1 FROM way w JOIN public.content_translation_table t ON t.kind = 'question' AND t.content_id = p_question AND t.into_code = w.code AND t.state = 'approved' WHERE w.n < 10
  )
  SELECT u.users_id FROM (SELECT code, n FROM way ORDER BY n DESC LIMIT 1) f JOIN public.users_table u ON u.users_id::text = p_created_by ->> f.code
   WHERE f.n > 0 AND u.users_id::text IS DISTINCT FROM p_created_by ->> p_locale;
$$;
CREATE OR REPLACE FUNCTION public.pay_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  member_record       RECORD;
  member_id           UUID;
  amount_due          NUMERIC := 0;
  already_paid_amount NUMERIC := 0;
  remaining_amount    NUMERIC := 0;
  creator_share       NUMERIC;
  reviewer_share      NUMERIC;
  winner_payout       NUMERIC;
  loser_payout        NUMERIC;
  dev_charge_rate     NUMERIC;
  dev_charge_amount   NUMERIC;
  entry_fee           NUMERIC;
  question_count      INTEGER;
  players_count       INTEGER;
  transaction_details JSONB;
  receiver_profile    JSONB;
  sender_profile      JSONB;
  t_id                UUID;
  response_status     TEXT;
  game_mode           TEXT;
  revenue_role        JSONB;
  transaction_id_text TEXT;
  total_pool          NUMERIC;
  base_shares_total   NUMERIC;
  role_pool           NUMERIC;
  total_weights       NUMERIC;
  pool_data           RECORD;
  role_key            TEXT;
  role_val            NUMERIC;
  contributors_paid   NUMERIC := 0;
  -- _translate_01: what the first writer keeps of the writer's share when a translation of theirs is played.
  writer_part         NUMERIC := LEAST(_translate_cfg('translate_writer_share', 20), 100) / 100.0;
BEGIN
  SELECT *
  INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF pool_data.pools_completed_at IS NULL OR pool_data.pools_paid_at IS NOT NULL THEN
    RETURN;
  END IF;

  SELECT COUNT(*)
  INTO players_count
  FROM pools_members_table
  WHERE pools_id = p_pool_id;

  SELECT
    ct.challenge_creator_share::NUMERIC,
    ct.challenge_reviewer_share::NUMERIC,
    gmt.game_mode_checker,
    ct.challenge_role_share,
    ct.challenge_top_share::NUMERIC,
    ct.challenge_mid_share::NUMERIC,
    ct.challenge_development_charge::NUMERIC,
    ct.challenge_price::NUMERIC,
    COUNT(pqt.questions_id)
  INTO
    creator_share,
    reviewer_share,
    game_mode,
    revenue_role,
    winner_payout,
    loser_payout,
    dev_charge_rate,
    entry_fee,
    question_count
  FROM pools_table pt
  JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id
  JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
  LEFT JOIN pools_question_table pqt ON pqt.pools_id = pt.pools_id
  WHERE pt.pools_id = p_pool_id
  GROUP BY
    ct.challenge_creator_share,
    ct.challenge_reviewer_share,
    gmt.game_mode_checker,
    ct.challenge_role_share,
    ct.challenge_top_share,
    ct.challenge_mid_share,
    ct.challenge_development_charge,
    ct.challenge_price;

  IF game_mode = 'GameMode.1v1' THEN
    total_pool := entry_fee * 2;
    dev_charge_amount := total_pool - (winner_payout + loser_payout);
  ELSE
    total_pool := players_count * entry_fee;
    CASE
      WHEN players_count = 6 THEN dev_charge_amount := total_pool * 0.0238;
      WHEN players_count = 7 THEN dev_charge_amount := total_pool * 0.0476;
      WHEN players_count = 8 THEN dev_charge_amount := total_pool * 0.0952;
      WHEN players_count = 9 THEN dev_charge_amount := total_pool * 0.1428;
      ELSE dev_charge_amount := total_pool * (dev_charge_rate / 100);
    END CASE;
  END IF;

  base_shares_total := question_count * (creator_share + reviewer_share);
  role_pool := GREATEST(dev_charge_amount - base_shares_total, 0);

  total_weights := 0;
  FOR role_key, role_val IN
    SELECT key, (value::TEXT)::NUMERIC
    FROM jsonb_each(revenue_role)
  LOOP
    total_weights := total_weights + COALESCE(role_val, 0);
  END LOOP;

  RAISE NOTICE
    'Pool %: questions=%, players=%, mode=%, dev_charge=%, base_total=%, role_pool=%, total_weights=%',
    p_pool_id, question_count, players_count, game_mode,
    dev_charge_amount, base_shares_total, role_pool, total_weights;

  FOR member_record IN
    WITH contributor_rows AS (
      SELECT
        (SELECT (translation)::UUID
         FROM translate(qt.questions_created_by, pt.pools_locale)) AS users_id,
        'creator'::TEXT AS assign,
        _question_writer(qt.questions_id, qt.questions_created_by, pt.pools_locale) AS writer
      FROM pools_question_table pqt
      JOIN pools_table pt ON pt.pools_id = pqt.pools_id
      JOIN questions_table qt ON qt.questions_id = pqt.questions_id
      WHERE pqt.pools_id = p_pool_id

      UNION ALL

      SELECT
        (SELECT (translation)::UUID
         FROM translate(qt.questions_reviewed_by, pt.pools_locale)) AS users_id,
        'reviewer'::TEXT AS assign,
        NULL::UUID AS writer
      FROM pools_question_table pqt
      JOIN pools_table pt ON pt.pools_id = pqt.pools_id
      JOIN questions_table qt ON qt.questions_id = pqt.questions_id
      WHERE pqt.pools_id = p_pool_id
    ),
    contributor_rows_with_role AS (
      SELECT
        cr.users_id,
        cr.assign,
        cr.writer,
        (
          (get_user_fields(cr.users_id, ARRAY['roles_checker']))->'roles_tables'
        )->>'roles_levels' AS member_type
      FROM contributor_rows cr
      WHERE cr.users_id IS NOT NULL
    ),
    contributor_amounts AS (
      SELECT
        crr.users_id,
        crr.assign,
        crr.writer,
        CASE crr.assign
          WHEN 'creator' THEN
            creator_share +
            CASE
              WHEN total_weights > 0 AND role_pool > 0
              THEN (
                COALESCE((revenue_role ->> crr.member_type)::NUMERIC, 0) / total_weights
              ) * role_pool / NULLIF(question_count, 0)
              ELSE 0
            END
          WHEN 'reviewer' THEN
            reviewer_share +
            CASE
              WHEN total_weights > 0 AND role_pool > 0
              THEN (
                COALESCE((revenue_role ->> crr.member_type)::NUMERIC, 0) / total_weights
              ) * role_pool / NULLIF(question_count, 0)
              ELSE 0
            END
          ELSE 0
        END AS row_amount
      FROM contributor_rows_with_role crr
    ),
    -- _translate_01: a translation pays its translator and the question's first writer out of the one writer's
    -- share, so the total is the same as for a question played in its first language.
    split_rows AS (
      SELECT ca.users_id, ca.assign,
             CASE WHEN ca.writer IS NULL THEN ca.row_amount ELSE ca.row_amount * (1 - writer_part) END AS row_amount,
             CASE WHEN ca.writer IS NULL THEN 0 ELSE ca.row_amount * (1 - writer_part) END AS as_translator,
             0::NUMERIC AS as_writer
      FROM contributor_amounts ca
      UNION ALL
      SELECT ca.writer, ca.assign, ca.row_amount * writer_part, 0, ca.row_amount * writer_part
      FROM contributor_amounts ca
      WHERE ca.writer IS NOT NULL
    )
    SELECT
      users_id,
      COALESCE(SUM(as_translator), 0) AS translator_due,
      COALESCE(SUM(as_writer), 0) AS writer_due,
      COALESCE(SUM(row_amount), 0) AS total_due,
      -- _earn_01: the split, for the earnings page.
      COALESCE(SUM(row_amount) FILTER (WHERE assign = 'creator'), 0) AS creator_due,
      COALESCE(SUM(row_amount) FILTER (WHERE assign = 'reviewer'), 0) AS reviewer_due
    FROM split_rows
    GROUP BY users_id
  LOOP
    member_id := member_record.users_id;
    amount_due := member_record.total_due;

    IF member_id IS NULL OR amount_due <= 0 THEN
      CONTINUE;
    END IF;

    -- _earn_01: contributor pay already made for this pool, from its own record. It used to sum every
    -- participation payment in the pool, so a creator who also won a prize there lost that much.
    SELECT COALESCE(SUM(cet.amount), 0)
    INTO already_paid_amount
    FROM contributor_earning_table cet
    WHERE cet.pools_id = p_pool_id
      AND cet.users_id = member_id;

    remaining_amount := GREATEST(amount_due - already_paid_amount, 0);

    IF remaining_amount <= 0 THEN
      RAISE NOTICE 'Skipping member % — already fully paid for pool %', member_id, p_pool_id;
      contributors_paid := contributors_paid + already_paid_amount;
      CONTINUE;
    END IF;

    SELECT *
    INTO receiver_profile
    FROM create_or_get_academix_profile(member_id);

    SELECT *
    INTO sender_profile
    FROM create_or_get_wallet_profile(member_id, '', '', '', '');

    IF sender_profile IS NULL OR receiver_profile IS NULL THEN
      RAISE WARNING
        'Skipping %: missing profile (sender=%, receiver=%)',
        member_id,
        sender_profile IS NOT NULL,
        receiver_profile IS NOT NULL;
      contributors_paid := contributors_paid + already_paid_amount;
      CONTINUE;
    END IF;

    SELECT *
    INTO transaction_details
    FROM handle_user_payment(
      member_id,
      (sender_profile ->>'payment_profile_id')::UUID,
      (receiver_profile ->>'payment_profile_id')::UUID,
      remaining_amount,
      'TransactionType.participation',
      'en',
      '', '', '', ''
    );

    IF transaction_details IS NULL THEN
      RAISE WARNING 'handle_user_payment returned NULL for member %', member_id;
      contributors_paid := contributors_paid + already_paid_amount;
      CONTINUE;
    END IF;

    response_status := transaction_details ->>'status';
    transaction_id_text := transaction_details ->'transaction_details'->>'transaction_id';

    IF response_status = 'Payment.success' AND transaction_id_text IS NOT NULL THEN
      contributors_paid := contributors_paid + already_paid_amount + remaining_amount;
      t_id := transaction_id_text::UUID;
      INSERT INTO contributor_earning_table (pools_id, users_id, amount, creator_amount, reviewer_amount, translator_amount, writer_amount, transaction_id)
      VALUES (p_pool_id, member_id, remaining_amount, member_record.creator_due, member_record.reviewer_due, member_record.translator_due, member_record.writer_due, t_id);

      UPDATE transaction_table
      SET pools_id = p_pool_id
      WHERE transaction_id = t_id;
    ELSE
      RAISE WARNING
        'Payment failed for member %: status=%, tx_id=%',
        member_id, response_status, transaction_id_text;
      contributors_paid := contributors_paid + already_paid_amount;
    END IF;
  END LOOP;

  UPDATE pools_table
  SET
    pools_paid_at = clock_timestamp(),
    pools_contributors_paid = contributors_paid,
    pools_platform_kept = (
      ((pool_data.pools_total_amount - pool_data.pools_dev_charge) - pool_data.pools_members_paid)
      + (pool_data.pools_dev_charge - contributors_paid)
    )
  WHERE pools_id = pool_data.pools_id;

  RETURN;
END;
$function$;
CREATE OR REPLACE FUNCTION public.get_my_earnings(p_weeks integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_weeks int := greatest(4, least(coalesce(p_weeks, 12), 52));
  v_out jsonb;
BEGIN
  WITH src AS (
    SELECT 'questions'::text AS source, c.amount, c.created AS at, c.pools_id
      FROM public.contributor_earning_table c WHERE c.users_id = v_me
    UNION ALL
    SELECT 'prizes', m.pools_members_paid_amount, coalesce(nullif(p.pools_completed_at, '')::timestamptz, m.pools_members_created_at::timestamptz), m.pools_id
      FROM public.pools_members_table m JOIN public.pools_table p ON p.pools_id = m.pools_id
     WHERE m.users_id = v_me AND coalesce(m.pools_members_paid_amount, 0) > 0
    UNION ALL
    SELECT 'invites', e.amount, e.created, e.pools_id
      FROM public.invite_earning_table e WHERE e.inviter = v_me
  ),
  weeks AS (
    SELECT generate_series(date_trunc('week', now()) - (v_weeks - 1) * interval '1 week', date_trunc('week', now()), interval '1 week') AS wk
  )
  SELECT jsonb_build_object(
    -- _translate_01: parts of 'questions': what they translated, and what others translated of theirs.
    'translations', (SELECT round(coalesce(sum(translator_amount), 0), 2) FROM public.contributor_earning_table WHERE users_id = v_me),
    'translated_by_others', (SELECT round(coalesce(sum(writer_amount), 0), 2) FROM public.contributor_earning_table WHERE users_id = v_me),
    'writer_share', LEAST(public._translate_cfg('translate_writer_share', 20), 100),
    'total', (SELECT round(coalesce(sum(amount), 0), 2) FROM src),
    'month', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE at >= date_trunc('month', now())),
    'by_source', jsonb_build_object(
      'questions', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'questions'),
      'prizes',    (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'prizes'),
      'invites',   (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'invites')),
    'weekly', (SELECT jsonb_agg(jsonb_build_object(
                 'week', to_char(w.wk, 'YYYY-MM-DD'),
                 'questions', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'questions' AND at >= w.wk AND at < w.wk + interval '1 week'),
                 'prizes',    (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'prizes' AND at >= w.wk AND at < w.wk + interval '1 week'),
                 'invites',   (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'invites' AND at >= w.wk AND at < w.wk + interval '1 week'))
               ORDER BY w.wk) FROM weeks w),
    'latest', (SELECT coalesce(jsonb_agg(jsonb_build_object('source', source, 'amount', round(amount, 2), 'at', at, 'pools_id', pools_id) ORDER BY at DESC), '[]'::jsonb)
                 FROM (SELECT * FROM src ORDER BY at DESC LIMIT 10) l))
  INTO v_out;
  RETURN v_out;
END;
$function$;
REVOKE ALL ON FUNCTION public._question_writer(uuid, jsonb, text) FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public._topic_games_roll(), public._translate_cfg(text, integer), public._control_into(jsonb, text, text), public._translator(), public._translator_proven(uuid), public._translation_source(text, uuid, text), public._translation_open(text, uuid, text, text), public._translation_card(uuid), public._translation_checker() FROM PUBLIC, anon, authenticated;
-- Read by functions that run as the player; the '/rpc/_' rule keeps them from being called straight.
REVOKE ALL ON FUNCTION public._questions_seen(uuid[], uuid), public._my_language(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._questions_seen(uuid[], uuid), public._my_language(uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.translate_home(text), public.translate_set_from(text), public.translate_next(uuid), public.translate_fix(uuid), public.translate_save(uuid, jsonb), public.translate_check_next(uuid), public.translate_decide(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.translate_home(text), public.translate_set_from(text), public.translate_next(uuid), public.translate_fix(uuid), public.translate_save(uuid, jsonb), public.translate_check_next(uuid), public.translate_decide(uuid, boolean, text) TO authenticated;
-- Read by pay_pool_quiz, which runs as the server.
GRANT EXECUTE ON FUNCTION public._question_writer(uuid, jsonb, text), public._translate_cfg(text, integer) TO service_role;
COMMIT;
