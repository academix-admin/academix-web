-- _search_02_subjects: search and the feed know the SUBJECT, not only the family (owner, 29 Dec 2026: "an accountant cannot even just
-- put accounting and they keep getting quizzes on accounting"). Subjects have everyday words and are found when nearly spelled; every
-- feed quiz carries its subject; what a person answers, skips, likes and practises is learned per subject, and the visitor's feed can be asked for one.
BEGIN;
CREATE TABLE public.subject_table (
  subject    text PRIMARY KEY,                -- the practice topic's English name
  topics_id  uuid,                            -- its practice topic, when there is one
  feed_topic text NOT NULL,                   -- its family in the feed
  names      text NOT NULL,                   -- plain, English and French
  words      text NOT NULL                    -- plain everyday words people search with
);
CREATE TABLE public.feed_subject_taste_table (
  users_id   uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  subject    text NOT NULL REFERENCES public.subject_table (subject) ON DELETE CASCADE,
  weight     numeric NOT NULL DEFAULT 0 CHECK (weight BETWEEN -4 AND 10),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (users_id, subject)
);
ALTER TABLE public.subject_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.feed_subject_taste_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.subject_table, public.feed_subject_taste_table FROM anon, authenticated;
INSERT INTO public.subject_table (subject, topics_id, feed_topic, names, words)
SELECT v.name, t.topics_id, v.family, _feed_plain(concat_ws(' ', v.name, t.topics_identity ->> 'fr')), _feed_plain(v.words)
  FROM (VALUES
 ('Mathematics', 'maths', 'math maths arithmetic algebra geometry trigonometry fractions percentages waec jamb neco mathematiques calcul'),
 ('Further Mathematics', 'maths', 'further maths calculus vectors matrices integration differentiation statistics waec jamb mathematiques'),
 ('English Language', 'words', 'grammar vocabulary spelling comprehension synonyms antonyms oral english waec jamb neco anglais grammaire'),
 ('Literature in English', 'words', 'lit poem poetry drama prose novel shakespeare figures of speech waec jamb litterature poesie'),
 ('Nigerian Literature and Writers', 'words', 'achebe soyinka adichie books novels authors writers ecrivains'),
 ('Physics', 'science', 'motion energy electricity force waves optics heat waec jamb neco physique engineer engineering'),
 ('Chemistry', 'science', 'elements atoms acids bases reactions periodic table organic waec jamb neco chimie pharmacist pharmacy'),
 ('Biology', 'science', 'cells genetics ecology plants animals doctor nurse nursing medicine medical waec jamb neco biologie'),
 ('Basic Science', 'science', 'integrated science junior jss bece sciences'),
 ('Agricultural Science', 'nature', 'agric agriculture farming farmer crops soil livestock waec jamb neco ferme'),
 ('Economics', 'money', 'economist demand supply market inflation gdp trade waec jamb neco economie'),
 ('Commerce', 'money', 'trade trader retail wholesale banking insurance transport business studies waec jamb neco'),
 ('Financial Accounting', 'money', 'accounting accountant accountants accounts account bookkeeping bookkeeper ledger journal balance sheet debit credit audit auditor trial balance depreciation ican acca cost waec jamb neco comptabilite comptable'),
 ('Marketing', 'money', 'marketer advertising adverts branding brand sales salesperson customer promotion digital'),
 ('Business and Money Basics', 'money', 'business entrepreneur entrepreneurship finance money saving budget invest investing investment bank loan argent entreprise'),
 ('The Nigerian Economy and the Naira', 'money', 'naira economy cbn central bank oil exchange rate currency tax economie monnaie'),
 ('Government', 'nigeria', 'politics democracy constitution political science arms of government law lawyer waec jamb neco politique'),
 ('Civic Education', 'nigeria', 'civic rights duties citizen citizenship national values waec jamb neco'),
 ('History', 'nigeria', 'histoire past empires colonial waec jamb neco'),
 ('Social Studies', 'nigeria', 'society family culture junior jss bece'),
 ('Geography', 'world', 'map maps climate rivers rocks weather waec jamb neco geographie'),
 ('Computer Studies', 'tech', 'computer computers ict data processing hardware software keyboard waec jamb neco informatique'),
 ('Health Education', 'skills', 'first aid hygiene nutrition disease sante'),
 ('Technology and Computing', 'tech', 'tech phones internet ai programming coding coder developer software apps technologie'),
 ('Inventions and Inventors', 'tech', 'inventor invention discoveries discovery who invented inventeurs'),
 ('Space and Astronomy', 'science', 'planets stars moon sun nasa astronaut galaxy espace'),
 ('Science and Nature', 'science', 'sciences nature experiments how things work'),
 ('The Human Body and Health', 'science', 'anatomy organs heart brain body doctor nurse nursing medical corps sante'),
 ('Animals and Wildlife', 'nature', 'animal lion elephant birds fish insects zoo wildlife animaux'),
 ('Nigerian History before 1900', 'nigeria', 'benin oyo sokoto kanem borno hausa kingdoms empire caliphate pre colonial histoire'),
 ('Nigerian History from 1900 to Independence', 'nigeria', 'colonial amalgamation 1914 lugard macaulay azikiwe awolowo independence 1960 histoire'),
 ('Nigerian History since Independence', 'nigeria', 'civil war biafra military coup republic abacha obasanjo democracy 1999 histoire'),
 ('Nigerian Government and Constitution', 'nigeria', 'president senate house of representatives governor law court lawyer constitution politics'),
 ('Nigerian States and Capitals', 'nigeria', 'states capital lagos abuja kano rivers slogans etats'),
 ('Nigerian Geography', 'nigeria', 'niger benue river plateau zones geographie'),
 ('Nigerian Landmarks and Tourism', 'nigeria', 'tourist zuma rock olumo yankari obudu travel tourisme'),
 ('Nigerian Culture and Festivals', 'nigeria', 'yoruba igbo hausa tribe tradition festival wedding masquerade argungu osun culture fete'),
 ('Nigerian Food', 'food', 'jollof egusi suya amala eba pounded yam soup recipe cook cooking cuisine'),
 ('Nigerian Music', 'music', 'afrobeats afrobeat fela wizkid davido burna boy highlife juju fuji songs singer musique'),
 ('Music Around the World', 'music', 'songs singer pop rap jazz classical instruments musique'),
 ('Nollywood', 'nigeria', 'nigerian movies films actors actress genevieve kunle afolayan cinema'),
 ('Films and Animation', 'world', 'movies movie film films disney pixar hollywood cartoon cartoons actors cinema'),
 ('Nigerian Football', 'football', 'super eagles super falcons npfl okocha osimhen soccer ball afcon'),
 ('World Football', 'football', 'world cup champions league premier league messi ronaldo soccer ball fifa'),
 ('Other Sports and the Olympics', 'world', 'sport sports olympics athletics basketball tennis boxing swimming running jeux olympiques'),
 ('Notable Nigerians', 'nigeria', 'famous people dangote celebrities who is personalities celebres'),
 ('World History', 'world', 'world war ancient rome egypt greece empires revolution histoire du monde'),
 ('World Geography', 'world', 'continents oceans mountains rivers deserts countries geographie'),
 ('Capitals of the World', 'world', 'capital cities countries capitales'),
 ('Africa: Countries and History', 'world', 'african countries ghana kenya egypt south africa mandela nkrumah afrique')
  ) v(name, family, words)
  LEFT JOIN LATERAL (SELECT x.topics_id, x.topics_identity FROM topics_table x WHERE x.topics_identity ->> 'en' = v.name AND x.topics_visible
     ORDER BY (SELECT count(*) FROM question_bank_topic_table b WHERE b.bank_topic_published_topic_id = x.topics_id) DESC LIMIT 1) t ON true;

-- Every word must mean the subject; a hit in its name counts most. Exam and filler words say nothing about which one.
CREATE FUNCTION public._find_subjects(p_text text) RETURNS TABLE (subject text, topics_id uuid, score real) LANGUAGE sql STABLE SET search_path TO 'public', 'extensions' AS $f$
  WITH w AS (SELECT DISTINCT x FROM unnest(string_to_array(_feed_plain(left(p_text, 80)), ' ')) x WHERE length(x) > 1
      AND x NOT IN ('the', 'of', 'in', 'is', 'to', 'for', 'and', 'on', 'my', 'about', 'quiz', 'quizzes', 'question', 'questions', 'past', 'exam', 'exams', 'test', 'practice', 'practise', 'topic', 'le', 'la', 'les', 'de', 'des', 'du', 'et', 'sur', 'un', 'une') LIMIT 6),
  hit AS (SELECT s.subject, s.topics_id, w.x, greatest(word_similarity(w.x, s.names) * 2, word_similarity(w.x, s.words) * 1.4) AS o,
                 greatest(word_similarity(w.x, s.names), word_similarity(w.x, s.words)) AS near FROM subject_table s CROSS JOIN w),
  each AS (SELECT h.subject, h.topics_id, sum(h.o)::real AS score, min(h.near) AS near, bool_and(length(h.x) >= 5) AS long FROM hit h GROUP BY 1, 2)
  -- A letter wrong in the middle ("phisics") scores lower, so such a match counts only for longer words and when nothing fits better.
  SELECT e.subject, e.topics_id, e.score FROM each e WHERE e.near >= 0.6 OR (e.near >= 0.42 AND e.long AND NOT EXISTS (SELECT 1 FROM each x WHERE x.near >= 0.6))
   ORDER BY e.score DESC, length(e.subject), 1 LIMIT 12 $f$;
-- What a quiz is about, from its title. Only a sure match, and only in the family it was posted to.
CREATE FUNCTION public._subject_of(p_title text, p_topic text) RETURNS text LANGUAGE sql STABLE SET search_path TO 'public', 'extensions' AS $f$
  SELECT coalesce(
    (SELECT s.subject FROM subject_table s WHERE ' ' || _feed_plain(p_title) || ' ' LIKE '% ' || _feed_plain(s.subject) || ' %' ORDER BY length(s.subject) DESC LIMIT 1),
    (SELECT s.subject FROM subject_table s CROSS JOIN LATERAL (SELECT max(word_similarity(w, s.names || ' ' || s.words)) AS near, max(length(w)) FILTER (WHERE ' ' || s.names || ' ' || s.words || ' ' LIKE '% ' || w || ' %') AS whole
         FROM unnest(string_to_array(_feed_plain(p_title), ' ')) w WHERE length(w) >= 5) x WHERE s.feed_topic = p_topic AND x.near = 1 AND x.whole IS NOT NULL ORDER BY x.whole DESC, s.subject LIMIT 1)) $f$;
CREATE FUNCTION public._feed_taste_subject(p_uid uuid, p_subject text, p_by numeric) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  INSERT INTO feed_subject_taste_table AS t (users_id, subject, weight) SELECT p_uid, p_subject, greatest(-4, least(10, p_by)) WHERE p_subject IS NOT NULL
  ON CONFLICT (users_id, subject) DO UPDATE SET updated_at = now(),
    weight = greatest(-4, least(10, t.weight + CASE WHEN p_by > 0 THEN p_by * (1 - greatest(t.weight, 0) / 10) ELSE p_by END)) $f$;
CREATE FUNCTION public._feed_taste_quiz(p_uid uuid, f feed_quiz_table, p_by numeric) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN PERFORM _feed_taste(p_uid, f.feed_topic, p_by); PERFORM _feed_taste_subject(p_uid, f.subject, p_by); END $f$;

ALTER TABLE public.feed_quiz_table ADD COLUMN subject text REFERENCES public.subject_table (subject) ON DELETE SET NULL;
CREATE INDEX feed_quiz_subject_idx ON public.feed_quiz_table (locale, subject, quality DESC) WHERE hidden_at IS NULL AND subject IS NOT NULL;
UPDATE public.feed_quiz_table f SET subject = _subject_of(s.share_quiz_title, f.feed_topic) FROM public.share_quiz_table s WHERE s.share_quiz_id = f.share_quiz_id;

-- Practising a topic says more than a swipe does.
CREATE FUNCTION public._practice_taste() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE s subject_table;
BEGIN
  SELECT * INTO s FROM subject_table WHERE topics_id = NEW.topics_id LIMIT 1;
  IF s.subject IS NOT NULL THEN PERFORM _feed_taste_subject(NEW.users_id, s.subject, 2); PERFORM _feed_taste(NEW.users_id, s.feed_topic, 0.5); END IF;
  RETURN NEW;
EXCEPTION WHEN others THEN RETURN NEW;   -- a round never fails because of this
END $f$;
CREATE TRIGGER practice_taste AFTER INSERT ON public.practice_round_table FOR EACH ROW EXECUTE FUNCTION public._practice_taste();
-- Who already practised what, so the feed knows them from the first card.
INSERT INTO public.feed_subject_taste_table (users_id, subject, weight, updated_at)
SELECT r.users_id, s.subject, least(6, count(*) * 1.5), max(r.started_at) FROM public.practice_round_table r JOIN public.subject_table s ON s.topics_id = r.topics_id WHERE r.users_id IS NOT NULL GROUP BY 1, 2 ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public._feed_quiz_json(p_quiz uuid, p_uid uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('id', f.share_quiz_id, 'code', s.share_quiz_code, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'subject', f.subject,
    'topic_name', coalesce(t.names ->> p_locale, t.names ->> 'en'), 'scene', f.scene, 'beat', f.beat, 'checked', f.checked_at IS NOT NULL, 'asked', CASE WHEN f.maker <> p_uid THEN NULL WHEN f.ask_no_at IS NOT NULL THEN 'no' WHEN f.ask_at IS NOT NULL THEN 'waiting' END,
    'questions', (SELECT count(*) FROM share_question_table q WHERE q.share_quiz_id = f.share_quiz_id),
    'likes', f.likes, 'plays', f.plays, 'finish', CASE WHEN f.plays >= 10 THEN round(100.0 * f.finishes / f.plays)::int END,
    'comments', (SELECT count(*) FROM share_comment_table c WHERE c.share_quiz_id = f.share_quiz_id AND c.share_comment_hidden IS NULL),
    'maker', jsonb_build_object('id', f.maker, 'username', u.users_username, 'name', u.users_names, 'image', u.users_image,
      'seal', _seal(f.maker), 'official', f.maker = (SELECT official FROM feed_setting_table), 'me', f.maker = p_uid,
      'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = p_uid AND w.users_creator_id = f.maker)),
    'liked', EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = p_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind = 'like'),
    'saved', EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = p_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind = 'save'),
    'played', EXISTS (SELECT 1 FROM share_attempt_table a WHERE a.share_attempt_player = p_uid AND a.share_quiz_id = f.share_quiz_id AND a.share_attempt_done IS NOT NULL))
  FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) JOIN users_table u ON u.users_id = f.maker JOIN feed_topic_table t ON t.feed_topic = f.feed_topic
  WHERE f.share_quiz_id = p_quiz $function$;

CREATE OR REPLACE FUNCTION public._feed_put(p_quiz uuid, p_maker uuid, p_topic text, p_scene text, p_beat text, p_locale text, p_state text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM feed_topic_table WHERE feed_topic = p_topic AND active) THEN RAISE EXCEPTION 'feed_topic_needed'; END IF;
  -- [_pictures_01] a picture and a beat are codes now; a phone that hasn't updated still sends the family alone.
  IF coalesce(p_scene, '') !~ '^[a-z]{2,20}(-[0-9a-z]{2})?$' THEN RAISE EXCEPTION 'feed_picture_needed'; END IF;
  IF coalesce(p_beat, '') !~ '^[a-z]{2,20}(-[0-9a-z]{2})?$' THEN RAISE EXCEPTION 'feed_beat_needed'; END IF;
  -- The feed shows the answers one by one, so a quiz with a prize can't be in it.
  IF EXISTS (SELECT 1 FROM share_reward_table WHERE share_quiz_id = p_quiz) THEN RAISE EXCEPTION 'feed_has_reward'; END IF;
  INSERT INTO feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker, state_code)
  VALUES (p_quiz, p_topic, lower(left(coalesce(p_locale, 'en'), 2)), _feed_free_scene(p_maker, p_scene), p_beat, p_maker, p_state);
  INSERT INTO feed_search_table (share_quiz_id, search_text)
  SELECT p_quiz, left(_feed_plain(concat_ws(' ', s.share_quiz_title, t.names ->> 'en', t.names ->> 'fr', t.words, u.users_names, u.users_username,
           (SELECT string_agg(q.share_question_body || ' ' || o.share_option_body, ' ') FROM share_question_table q
              JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = p_quiz))), 4000)
    FROM share_quiz_table s JOIN users_table u ON u.users_id = p_maker JOIN feed_topic_table t ON t.feed_topic = p_topic WHERE s.share_quiz_id = p_quiz;
  -- [_search_02] what it is about, when its title says so: "Financial Accounting 3", "Accounting for beginners".
  UPDATE feed_quiz_table SET subject = _subject_of((SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = p_quiz), p_topic) WHERE share_quiz_id = p_quiz;
END $function$;

CREATE OR REPLACE FUNCTION public._feed_take_events(p_uid uuid, p_events jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE e jsonb; v_id uuid; f feed_quiz_table; v_new boolean; v_uuid text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
  IF jsonb_typeof(p_events) IS DISTINCT FROM 'array' THEN RETURN; END IF;
  FOR e IN SELECT v FROM jsonb_array_elements(p_events) WITH ORDINALITY a(v, o) WHERE o <= 100 AND jsonb_typeof(v) = 'object' AND v ->> 'q' ~ v_uuid ORDER BY o LOOP
    v_id := (e ->> 'q')::uuid;
    IF e ->> 'k' = 'answer' THEN
      IF e ->> 'o' ~ v_uuid THEN PERFORM _feed_answer(p_uid, v_id, (e ->> 'o')::uuid); END IF;
      CONTINUE;
    END IF;
    SELECT x.* INTO f FROM feed_quiz_table x JOIN share_question_table q USING (share_quiz_id) WHERE q.share_question_id = v_id;
    CONTINUE WHEN f.share_quiz_id IS NULL OR e ->> 'k' NOT IN ('show', 'skip');
    -- [_search_02] seen again counts from now: a question passed over used to come back first on every visit once three days had gone.
    INSERT INTO feed_seen_table AS s (users_id, share_question_id, share_quiz_id) VALUES (p_uid, v_id, f.share_quiz_id)
      ON CONFLICT (users_id, share_question_id) DO UPDATE SET seen_at = now() WHERE s.seen_at < now() - interval '1 hour' RETURNING xmax = 0 INTO v_new;
    CONTINUE WHEN v_new IS NOT TRUE OR f.maker = p_uid;
    INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'show');
    IF e ->> 'k' = 'skip' THEN
      INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'skip');
      PERFORM _feed_taste_quiz(p_uid, f, -0.6);
    END IF;
  END LOOP;
END $function$;

CREATE OR REPLACE FUNCTION public._feed_answer(v_uid uuid, p_question uuid, p_option uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE f feed_quiz_table; v_right boolean;
BEGIN
  SELECT x.* INTO f FROM feed_quiz_table x JOIN share_question_table q USING (share_quiz_id) WHERE q.share_question_id = p_question AND x.hidden_at IS NULL;
  IF f.share_quiz_id IS NULL THEN RETURN 'gone'; END IF;
  SELECT share_option_is_correct INTO v_right FROM share_option_table WHERE share_option_id = p_option AND share_question_id = p_question;
  IF v_right IS NULL THEN RETURN 'bad'; END IF;
  INSERT INTO feed_seen_table (users_id, share_question_id, share_quiz_id) VALUES (v_uid, p_question, f.share_quiz_id) ON CONFLICT DO NOTHING;
  IF FOUND AND f.maker <> v_uid THEN INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'show'); END IF;
  UPDATE feed_seen_table SET share_option_id = p_option, was_right = v_right, answered_at = now(), seen_at = now()
   WHERE users_id = v_uid AND share_question_id = p_question AND answered_at IS NULL;
  IF NOT FOUND THEN
    UPDATE feed_seen_table SET was_right = was_right OR v_right, seen_at = now() WHERE users_id = v_uid AND share_question_id = p_question;
    RETURN 'again';
  END IF;
  IF f.maker <> v_uid THEN
    INSERT INTO feed_event_table (share_quiz_id, share_question_id, kind) SELECT f.share_quiz_id, p_question, k FROM unnest(CASE WHEN v_right THEN ARRAY['answer', 'right'] ELSE ARRAY['answer'] END) k;
    PERFORM _feed_taste_quiz(v_uid, f, CASE WHEN v_right THEN 1.0 ELSE 0.5 END);
  END IF;
  RETURN CASE WHEN v_right THEN 'right' ELSE 'wrong' END;
END $function$;

CREATE OR REPLACE FUNCTION public.feed_mark(p_quiz uuid, p_kind text, p_on boolean DEFAULT true, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); f feed_quiz_table; v_by numeric; v_reports int;
BEGIN
  SELECT * INTO f FROM feed_quiz_table WHERE share_quiz_id = p_quiz;
  IF f.share_quiz_id IS NULL OR p_kind NOT IN ('like', 'save', 'share', 'play', 'hide', 'report') THEN RETURN jsonb_build_object('status', 'Feed.gone'); END IF;
  v_by := CASE p_kind WHEN 'like' THEN 1.5 WHEN 'save' THEN 1 WHEN 'share' THEN 2 WHEN 'play' THEN 2 WHEN 'hide' THEN -3 ELSE 0 END;
  IF p_on THEN
    INSERT INTO feed_mark_table (users_id, share_quiz_id, kind, state_code, note) VALUES (v_uid, p_quiz, p_kind, _feed_state(), left(p_note, 200)) ON CONFLICT DO NOTHING;
  ELSIF p_kind IN ('like', 'save', 'hide') THEN
    DELETE FROM feed_mark_table WHERE users_id = v_uid AND share_quiz_id = p_quiz AND kind = p_kind;
    v_by := -v_by;
  ELSE RETURN jsonb_build_object('status', 'Feed.ok');
  END IF;
  IF FOUND AND f.maker <> v_uid THEN
    IF p_kind IN ('like', 'save', 'share') THEN INSERT INTO feed_event_table (share_quiz_id, kind, n) VALUES (p_quiz, p_kind, CASE WHEN p_on THEN 1 ELSE -1 END); END IF;
    PERFORM _feed_taste_quiz(v_uid, f, v_by);
  END IF;
  -- Five different people: out of the feed until a person looks (never for one Academix has checked).
  IF p_kind = 'report' AND f.checked_at IS NULL AND f.hidden_at IS NULL THEN
    SELECT count(*) INTO v_reports FROM feed_mark_table WHERE share_quiz_id = p_quiz AND kind = 'report';
    IF v_reports >= 5 THEN UPDATE feed_quiz_table SET hidden_at = now(), hidden_why = 'reports' WHERE share_quiz_id = p_quiz; END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'on', p_on);
END $function$;

CREATE OR REPLACE FUNCTION public.feed_next(p_locale text DEFAULT 'en'::text, p_mode text DEFAULT 'you'::text, p_have uuid[] DEFAULT '{}'::uuid[], p_events jsonb DEFAULT '[]'::jsonb, p_first uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 6)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := _share_account(); v_state text := _feed_state(); v_limit int := greatest(1, least(coalesce(p_limit, 6), 12));
  v_locale text := lower(left(coalesce(p_locale, 'en'), 2)); v_have uuid[] := coalesce(p_have[1:200], '{}');
  v_level numeric; v_cands jsonb; v_out jsonb := '[]'; c jsonb; v_at int; v_i int; v_topic text; v_maker text; v_quizzes text[] := '{}'; v_need int; v_new boolean;
BEGIN
  PERFORM _feed_take_events(v_uid, p_events);
  SELECT CASE WHEN count(*) >= 5 THEN 100.0 * count(*) FILTER (WHERE was_right) / count(*) ELSE 65 END INTO v_level
    FROM (SELECT was_right FROM feed_seen_table WHERE users_id = v_uid AND answered_at IS NOT NULL ORDER BY seen_at DESC LIMIT 60) x;
  -- What came last on the phone, so the next is a different topic and maker.
  SELECT coalesce(f.subject, f.feed_topic), f.maker::text INTO v_topic, v_maker FROM share_question_table q JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE q.share_question_id = v_have[cardinality(v_have)];

  WITH follow AS (SELECT users_creator_id AS id FROM users_followers_table WHERE users_id = v_uid),
  taste AS (SELECT feed_topic, weight FROM feed_taste_table WHERE users_id = v_uid),
  -- [_search_02] the exact subject (accounting, not only money). An interest fades over weeks; what they are into right now counts extra.
  likes AS MATERIALIZED (SELECT subject, weight * greatest(0.35, exp(-extract(epoch FROM now() - updated_at) / 1814400.0)) + CASE WHEN weight > 0 AND updated_at > now() - interval '30 minutes' THEN 1 ELSE 0 END AS weight
                           FROM feed_subject_taste_table WHERE users_id = v_uid),
  recent AS MATERIALIZED (SELECT share_quiz_id, count(*) AS n FROM feed_seen_table WHERE users_id = v_uid AND seen_at > now() - interval '1 day' GROUP BY 1),
  ids AS (   -- a few hundred worth scoring, each found by an index
    (SELECT share_quiz_id FROM feed_quiz_table WHERE p_mode <> 'following' AND locale = v_locale AND hidden_at IS NULL ORDER BY quality DESC LIMIT 200)
    UNION (SELECT share_quiz_id FROM feed_quiz_table WHERE p_mode <> 'following' AND locale = v_locale AND hidden_at IS NULL ORDER BY published_at DESC LIMIT 60)
    UNION (SELECT x.share_quiz_id FROM taste t CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.locale = v_locale AND f.feed_topic = t.feed_topic
             AND f.hidden_at IS NULL ORDER BY f.quality DESC LIMIT 40) x WHERE p_mode <> 'following' AND t.weight > 0)
    UNION (SELECT x.share_quiz_id FROM (SELECT subject FROM likes WHERE weight > 0 ORDER BY weight DESC LIMIT 8) t CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.locale = v_locale
             AND f.subject = t.subject AND f.hidden_at IS NULL ORDER BY f.quality DESC LIMIT 40) x WHERE p_mode <> 'following')
    UNION (SELECT x.share_quiz_id FROM follow w CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.maker = w.id AND f.hidden_at IS NULL
             ORDER BY f.published_at DESC LIMIT 20) x LIMIT 300)
    UNION (SELECT p_first WHERE p_first IS NOT NULL)),
  open AS (
    SELECT f.*, n.share_question_id AS qid, n.feed_answers AS qa, n.feed_rights AS qr, n.again, coalesce(t.weight, 0) AS w, coalesce(l.weight, 0) AS sw, (f.maker IN (SELECT id FROM follow)) AS followed,
           coalesce(d.n, 0) AS tired
      FROM ids JOIN feed_quiz_table f USING (share_quiz_id) JOIN share_quiz_table sq USING (share_quiz_id) LEFT JOIN taste t ON t.feed_topic = f.feed_topic LEFT JOIN likes l ON l.subject = f.subject LEFT JOIN recent d USING (share_quiz_id)
      CROSS JOIN LATERAL (   -- its next question for this person; one they got wrong or passed over may come back after 3 days
        SELECT q.share_question_id, q.feed_answers, q.feed_rights, s.users_id IS NOT NULL AS again
          FROM share_question_table q LEFT JOIN feed_seen_table s ON s.users_id = v_uid AND s.share_question_id = q.share_question_id
         WHERE q.share_quiz_id = f.share_quiz_id AND NOT q.share_question_id = ANY (v_have)
           AND (s.users_id IS NULL OR (s.was_right IS NOT TRUE AND s.seen_at < now() - interval '3 days') OR f.share_quiz_id = p_first)
         ORDER BY s.users_id IS NOT NULL, q.share_question_position LIMIT 1) n
     WHERE f.hidden_at IS NULL AND sq.share_quiz_status = 'open' AND (f.maker <> v_uid OR f.share_quiz_id = p_first)
       AND (f.share_quiz_id = p_first OR NOT EXISTS (SELECT 1 FROM share_attempt_table a WHERE a.share_attempt_player = v_uid AND a.share_quiz_id = f.share_quiz_id AND a.share_attempt_done IS NOT NULL))   -- played whole already
       AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = v_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind IN ('hide', 'report'))),
  scored AS (
    SELECT o.*, CASE WHEN o.share_quiz_id = p_first THEN 1000 ELSE 0 END
      + CASE WHEN sw > 0 THEN sw * 1.4 ELSE sw * 1.8 END + CASE WHEN w > 0 THEN w * 0.6 ELSE w * 1.6 END + CASE WHEN followed THEN 4 ELSE 0 END + CASE WHEN state_code = v_state THEN 1.4 ELSE 0 END + quality
      + 1.6 - abs(CASE WHEN qa >= 10 THEN 100.0 * qr / qa ELSE 65 END - v_level) / 18.0
      + 1.5 * exp(-extract(epoch FROM now() - published_at) / 604800.0) + CASE WHEN shows < 50 THEN 1.2 ELSE 0 END
      + random() * 1.8 - tired * 2.5 - CASE WHEN again THEN 3 ELSE 0 END AS score
    FROM open o),
  kept AS (SELECT s.*, row_number() OVER (PARTITION BY (sw >= 1 OR w >= 2) ORDER BY score DESC) AS place FROM scored s)
  SELECT coalesce(jsonb_agg(jsonb_build_object('quiz', share_quiz_id, 'q', qid, 'topic', coalesce(subject, feed_topic), 'known', sw >= 1 OR w >= 2, 'maker', maker, 'again', again, 'first', share_quiz_id = p_first,
           'why', to_jsonb(array_remove(ARRAY[CASE WHEN w >= 1 OR sw >= 1 THEN 'topic' END, CASE WHEN followed THEN 'follow' END, CASE WHEN state_code = v_state THEN 'state' END,
             CASE WHEN plays >= 10 AND finishes * 100 / plays >= 70 THEN 'finish' END, CASE WHEN published_at > now() - interval '3 days' THEN 'new' END], NULL))) ORDER BY score DESC), '[]')
    INTO v_cands FROM kept WHERE place <= CASE WHEN sw >= 1 OR w >= 2 THEN 60 ELSE 30 END OR share_quiz_id = p_first;

  -- Best first, but never the same maker or subject twice running while there is another. Every fifth is something new to them,
  -- so one evening of accounting does not become the only thing they ever see.
  WHILE jsonb_array_length(v_out) < v_limit AND jsonb_array_length(v_cands) > 0 LOOP
    v_at := NULL; v_new := (cardinality(v_have) + jsonb_array_length(v_out)) % 5 = 4 AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_cands) x WHERE NOT (x ->> 'known')::boolean);
    FOR v_need IN REVERSE 2..0 LOOP
      FOR v_i IN 0..jsonb_array_length(v_cands) - 1 LOOP
        c := v_cands -> v_i;
        IF (c ->> 'first')::boolean OR (NOT v_new OR NOT (c ->> 'known')::boolean) AND (CASE WHEN c ->> 'topic' IS DISTINCT FROM v_topic THEN 1 ELSE 0 END + CASE WHEN c ->> 'maker' IS DISTINCT FROM v_maker THEN 1 ELSE 0 END) >= v_need THEN v_at := v_i; EXIT; END IF;
      END LOOP;
      EXIT WHEN v_at IS NOT NULL;
    END LOOP;
    c := v_cands -> v_at; v_cands := v_cands - v_at; v_topic := c ->> 'topic'; v_maker := c ->> 'maker';
    v_out := v_out || jsonb_build_array(_feed_quiz_json((c ->> 'quiz')::uuid, v_uid, v_locale) || jsonb_build_object('why', c -> 'why', 'again', c -> 'again',
      'question', (SELECT jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note,
          'percent', CASE WHEN q.feed_answers >= 10 THEN round(100.0 * q.feed_rights / q.feed_answers)::int END,
          'correct', (SELECT o.share_option_id FROM share_option_table o WHERE o.share_question_id = q.share_question_id AND o.share_option_is_correct), 'options',
          (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body) ORDER BY md5(v_uid::text || o.share_option_id::text))
             FROM share_option_table o WHERE o.share_question_id = q.share_question_id)) FROM share_question_table q WHERE q.share_question_id = (c ->> 'q')::uuid)));
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', v_out, 'following', EXISTS (SELECT 1 FROM users_followers_table WHERE users_id = v_uid));
END $function$;

DROP FUNCTION public.feed_public(text, int);
CREATE OR REPLACE FUNCTION public.feed_public(p_locale text DEFAULT 'en'::text, p_page integer DEFAULT 0, p_about text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- Checked quizzes, and people's own once 30 have seen them and nobody reported them. Subjects take turns. Each quiz comes round again
-- with its next question, and the day decides which question it starts on. [_search_02] p_about: one subject only, for what this phone likes.
DECLARE v_l text := lower(left(coalesce(p_locale, 'en'), 2)); v_nobody uuid := '00000000-0000-0000-0000-000000000000';
        v_page int := least(greatest(coalesce(p_page, 0), 0), 49); v_ids uuid[]; v_n int; v_day int := (extract(epoch FROM now()) / 86400)::int; v_cards jsonb;
BEGIN
  IF (SELECT count(*) FROM (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL LIMIT 20) x) < 20 OR p_about IS NOT NULL AND NOT EXISTS (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL AND subject = p_about) THEN v_l := 'en'; END IF;
  SELECT array_agg(share_quiz_id ORDER BY turn, score DESC, share_quiz_id) INTO v_ids FROM (
    SELECT x.*, row_number() OVER (PARTITION BY coalesce(subject, feed_topic) ORDER BY score DESC, share_quiz_id) AS turn FROM (
      SELECT f.share_quiz_id, f.feed_topic, f.subject, f.quality + 1.5 * exp(-extract(epoch FROM date_trunc('hour', now()) - f.published_at) / 604800.0) + (abs(hashtext(f.share_quiz_id::text || v_day)) % 100) / 60.0 AS score
        FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id)
       WHERE (p_about IS NULL OR f.subject = p_about) AND f.locale = v_l AND f.hidden_at IS NULL AND s.share_quiz_status = 'open'
         AND (f.checked_at IS NOT NULL OR (f.shows >= 30 AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.share_quiz_id = f.share_quiz_id AND m.kind = 'report')))
       ORDER BY f.quality DESC LIMIT 400) x) y;
  v_n := coalesce(cardinality(v_ids), 0);
  IF v_n = 0 THEN RETURN '{"status": "Feed.ok", "cards": [], "more": false}'; END IF;
  SELECT coalesce(jsonb_agg(_feed_public_card(v_ids[(i % v_n) + 1], i / v_n, v_day, p_locale) ORDER BY i), '[]') INTO v_cards
    FROM generate_series(v_page * 20, v_page * 20 + 19) i WHERE i / v_n < 5;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', (SELECT coalesce(jsonb_agg(c), '[]') FROM jsonb_array_elements(v_cards) c WHERE c <> 'null'), 'more', (v_page * 20 + 20) / v_n < 5);
END $function$;

CREATE OR REPLACE FUNCTION public.feed_search(p_locale text DEFAULT 'en'::text, p_text text DEFAULT ''::text, p_limit integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_uid uuid := _share_account(); v_state text := _feed_state(); v_locale text := lower(left(coalesce(p_locale, 'en'), 2));
  v_limit int := greatest(1, least(coalesce(p_limit, 12), 30)); v_words text[]; v_any boolean; v_quizzes jsonb; v_people jsonb; v_about text[]; v_topics jsonb;
BEGIN
  v_words := ARRAY(SELECT DISTINCT w FROM unnest(string_to_array(_feed_plain(left(p_text, 80)), ' ')) w
                    WHERE length(w) > 1 AND w NOT IN ('the', 'of', 'in', 'is', 'for', 'and', 'about', 'quiz', 'le', 'la', 'les', 'de', 'des', 'du', 'et', 'sur') LIMIT 6);
  IF cardinality(v_words) = 0 THEN
    WITH hot AS (SELECT m.share_quiz_id, sum(CASE WHEN m.state_code = v_state THEN 3 ELSE 1 END) AS n, bool_or(m.state_code = v_state) AS here
                   FROM feed_mark_table m WHERE m.kind IN ('like', 'share', 'play') AND m.created_at > now() - interval '3 days' GROUP BY 1 ORDER BY 2 DESC LIMIT 100)
    SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, v_locale) ORDER BY x.o DESC), '[]'), coalesce(bool_or(x.here), false) INTO v_quizzes, v_any
      FROM (SELECT f.share_quiz_id, coalesce(h.n, 0) * 100 + f.quality AS o, h.here FROM feed_quiz_table f LEFT JOIN hot h USING (share_quiz_id)
             WHERE f.hidden_at IS NULL AND f.locale = v_locale ORDER BY 2 DESC LIMIT v_limit) x;
    RETURN jsonb_build_object('status', 'Feed.ok', 'rising', true, 'state', CASE WHEN v_any THEN v_state END, 'quizzes', v_quizzes, 'people', '[]'::jsonb, 'topics', '[]'::jsonb);
  END IF;
  -- [_search_02] a short word must be nearly right: at half, "math" was "match" and brought football.
  PERFORM set_config('pg_trgm.word_similarity_threshold', CASE WHEN (SELECT min(length(w)) FROM unnest(v_words) w) <= 5 THEN '0.65' ELSE '0.5' END, true);
  -- [_search_02] the subjects the words mean: "accountant", "acounting" and "ICAN" are all Financial Accounting.
  SELECT array_agg(s.subject ORDER BY s.score DESC), coalesce(jsonb_agg(jsonb_build_object('id', t.topics_id, 'name', t.topics_identity, 'image', t.topics_image) ORDER BY s.score DESC) FILTER (WHERE t.topics_id IS NOT NULL), '[]')
    INTO v_about, v_topics FROM _find_subjects(p_text) s LEFT JOIN LATERAL (SELECT x.topics_id, (SELECT translation FROM translate(x.topics_identity, v_locale)) AS topics_identity, x.topics_image
      FROM topics_table x WHERE x.topics_id = s.topics_id AND x.topics_visible AND EXISTS (SELECT 1 FROM questions_table q WHERE q.topics_id = x.topics_id AND q.questions_bank = 'practice' AND q.questions_visible AND q.questions_pulled_at IS NULL)) t ON true;
  -- Every word must be somewhere in it, nearly spelled is enough; a hit in the title counts most, then the topic.
  SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, v_locale) ORDER BY x.o DESC), '[]') INTO v_quizzes
    FROM (SELECT f.share_quiz_id, f.quality * 0.15 + CASE WHEN f.locale = v_locale THEN 0.5 ELSE 0 END + (SELECT sum(
                 3 * word_similarity(w, _feed_plain(s.share_quiz_title)) + 1.5 * word_similarity(w, _feed_plain((t.names ->> 'en') || ' ' || (t.names ->> 'fr'))) + word_similarity(w, f.search_text)) FROM unnest(v_words) w) + CASE WHEN f.subject = ANY (v_about) THEN 4 - 0.5 * array_position(v_about, f.subject) ELSE 0 END AS o
            FROM (SELECT * FROM (SELECT q.*, d.search_text FROM feed_search_table d JOIN feed_quiz_table q USING (share_quiz_id)   -- the best few hundred matches are scored closely
                   WHERE q.hidden_at IS NULL AND v_words[1] <% d.search_text AND NOT EXISTS (SELECT 1 FROM unnest(v_words) w WHERE NOT (w <% d.search_text))
                   ORDER BY q.quality DESC LIMIT 200) y
                  UNION SELECT q.*, d.search_text FROM feed_quiz_table q JOIN feed_search_table d USING (share_quiz_id) WHERE q.hidden_at IS NULL AND q.locale = v_locale AND q.subject = ANY (v_about[1:4])) f JOIN share_quiz_table s USING (share_quiz_id) JOIN feed_topic_table t ON t.feed_topic = f.feed_topic
           WHERE s.share_quiz_status = 'open' ORDER BY o DESC LIMIT v_limit) x;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.users_id, 'username', x.users_username, 'name', x.users_names, 'image', x.users_image, 'quizzes', x.n, 'seal', _seal(x.users_id),
           'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = v_uid AND w.users_creator_id = x.users_id)) ORDER BY x.o DESC, x.n DESC), '[]') INTO v_people
    FROM (SELECT u.users_id, u.users_username, u.users_names, u.users_image, m.n, (SELECT min(word_similarity(w, _feed_plain(u.users_names || ' ' || u.users_username))) FROM unnest(v_words) w) AS o
            FROM (SELECT maker, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) m JOIN users_table u ON u.users_id = m.maker WHERE u.users_id <> v_uid ORDER BY o DESC LIMIT 5) x
   WHERE x.o >= 0.6;
  RETURN jsonb_build_object('status', 'Feed.ok', 'rising', false, 'quizzes', v_quizzes, 'people', v_people, 'topics', v_topics);
END $function$;

-- Practice in the reader's language when the topic has it, in English until then: a list with nothing in it helps nobody.
CREATE FUNCTION public._practice_locale(p_topic uuid, p_locale text) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT CASE WHEN coalesce(p_locale, 'en') = 'en' OR (SELECT count(*) FROM (SELECT 1 FROM questions_table q WHERE q.topics_id = p_topic AND q.questions_bank = 'practice' AND q.questions_visible
      AND q.questions_pulled_at IS NULL AND q.questions_identity ? p_locale AND q.language_control ? p_locale LIMIT 3) x) = 3 THEN coalesce(p_locale, 'en') ELSE 'en' END $f$;
CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text, p_search_key text DEFAULT NULL::text, p_skip integer DEFAULT 0, p_limit_by integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- [_search_01] pages of at most 50, most questions first; one more is read to know whether there are more.
  -- [_search_02] a name also matches when nearly spelled or said in everyday words (_find_subjects), the closest first.
  WITH meant AS (SELECT s.topics_id, s.score FROM _find_subjects(p_search_key) s
  ), named AS (
    SELECT t.topics_id, coalesce(m.score, 0) AS score FROM topics_table t LEFT JOIN meant m USING (topics_id)
    WHERE t.topics_visible
      AND (NULLIF(btrim(p_search_key), '') IS NULL
        OR m.topics_id IS NOT NULL OR strpos(lower((SELECT translation FROM translate(t.topics_identity, p_locale))), lower(btrim(p_search_key))) > 0)
  ), counted AS (
    SELECT n.topics_id, n.score, count(*) AS n
    FROM named n
    CROSS JOIN LATERAL _practice_eligible(NULL, n.topics_id, _practice_locale(n.topics_id, p_locale)) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    GROUP BY n.topics_id, n.score
    HAVING count(*) >= 3
  ), page AS (
    SELECT c.topics_id, c.n, row_number() OVER (ORDER BY c.score DESC, c.n DESC, c.topics_id) AS at
    FROM counted c
    ORDER BY c.score DESC, c.n DESC, c.topics_id
    OFFSET greatest(coalesce(p_skip, 0), 0)
    LIMIT least(greatest(coalesce(p_limit_by, 30), 1), 50) + 1
  ), numbered AS (
    SELECT p.*, row_number() OVER (ORDER BY p.at) AS k FROM page p
  )
  SELECT jsonb_build_object('status', 'Practice.topics',
    'topics', COALESCE(jsonb_agg(_practice_topic_json(x.topics_id, p_locale) || jsonb_build_object('questions', x.n) ORDER BY x.at)
                FILTER (WHERE x.k <= least(greatest(coalesce(p_limit_by, 30), 1), 50)), '[]'::jsonb),
    'more', count(*) > least(greatest(coalesce(p_limit_by, 30), 1), 50))
  FROM numbered x
$function$;

CREATE OR REPLACE FUNCTION public.practice_public_round(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_ids uuid[]; v_n int := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
BEGIN
  SELECT array_agg(s.id) INTO v_ids FROM (
    SELECT e AS id
    FROM _practice_eligible(NULL, p_topic_id, _practice_locale(p_topic_id, p_locale)) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    ORDER BY random() LIMIT v_n) s;
  IF COALESCE(cardinality(v_ids), 0) < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', COALESCE(cardinality(v_ids), 0), 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.ready',
    'total', cardinality(v_ids),
    'topic', _practice_topic_json(p_topic_id, p_locale),
    'questions', (
      SELECT jsonb_agg(
        _practice_question_json(q.id, p_locale, q.id::text)
        || jsonb_build_object('correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = q.id AND ot.options_is_correct), '[]'::jsonb),
                              'explanation', _question_explanation(q.id, p_locale),
                              'source', (SELECT NULLIF(btrim(COALESCE(questions_source, '')), '') FROM questions_table WHERE questions_id = q.id))
        ORDER BY q.ord)
      FROM unnest(v_ids) WITH ORDINALITY AS q(id, ord)));
END;
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.practice_available(p_locale text, p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_avail int;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  -- The same rule as practice_start: a round needs 3 questions you may practise on the topic.
  SELECT count(*) INTO v_avail FROM (SELECT 1 FROM _practice_eligible(v_user, p_topic_id, p_locale) LIMIT 3) s;
  IF v_avail < 3 AND p_locale <> 'en' THEN SELECT count(*) INTO v_avail FROM (SELECT 1 FROM _practice_eligible(v_user, p_topic_id, 'en') LIMIT 3) s; END IF;
  RETURN jsonb_build_object('status', CASE WHEN v_avail >= 3 THEN 'Practice.available' ELSE 'Practice.not_enough' END);
END;
$function$;

DROP FUNCTION public.feed_public_quiz(text, text);
CREATE OR REPLACE FUNCTION public.feed_public_quiz(p_code text, p_locale text DEFAULT 'en'::text, p_question text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- [_search_02] p_question: the start of the question that was shared, so the link opens on it.
DECLARE v_quiz uuid; v_at int;
BEGIN
  SELECT f.share_quiz_id INTO v_quiz FROM share_quiz_table s JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE s.share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND s.share_quiz_status = 'open' AND f.hidden_at IS NULL;
  IF v_quiz IS NULL THEN RETURN '{"status": "Feed.gone"}'; END IF;
  IF p_question ~ '^[0-9a-f]{8}$' THEN
    SELECT x.at INTO v_at FROM (SELECT share_question_id AS id, (row_number() OVER (ORDER BY share_question_position) - 1)::int AS at FROM share_question_table WHERE share_quiz_id = v_quiz) x WHERE left(x.id::text, 8) = p_question LIMIT 1;
  END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'card', _feed_public_card(v_quiz, coalesce(v_at, 0), 0, p_locale),
    'answers', (SELECT jsonb_agg(jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note, 'correct', o.share_option_id, 'words', o.share_option_body) ORDER BY q.share_question_position)
                  FROM share_question_table q JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = v_quiz));
END $function$;

-- Official quizzes from free practice questions a person has read (never a paid one, never one pulled): five on one part of a subject, short enough for a card.
CREATE FUNCTION public._feed_fill(p_each int DEFAULT 8) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_owner uuid := (SELECT official FROM feed_setting_table); s record; g record; v jsonb; v_made int := 0; v_here int; v_n int; v_title text;
BEGIN
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  FOR s IN SELECT b.bank_topic_id, x.subject, x.feed_topic FROM question_bank_topic_table b JOIN subject_table x ON x.subject = b.bank_topic_name ORDER BY 2 LOOP
    SELECT count(*) INTO v_here FROM feed_quiz_table f WHERE f.maker = v_owner AND f.subject = s.subject AND f.locale = 'en';
    FOR g IN
      WITH free AS (
        SELECT d.bank_draft_id AS id, d.bank_draft_question AS q, d.bank_draft_options AS o, left(d.bank_draft_explanation, 240) AS e, coalesce(nullif(btrim(d.bank_draft_subtopic), ''), s.subject) AS part
          FROM question_bank_draft_table d WHERE d.bank_topic_id = s.bank_topic_id AND d.bank_draft_published_question_id IS NOT NULL AND _feed_draft_free(d)
           AND char_length(d.bank_draft_question) <= 110 AND jsonb_array_length(d.bank_draft_options) BETWEEN 2 AND 4
           AND (SELECT max(char_length(x ->> 'text')) <= 40 AND count(*) FILTER (WHERE (x ->> 'correct')::boolean) = 1 FROM jsonb_array_elements(d.bank_draft_options) x)),
      sized AS (SELECT f.*, count(*) OVER (PARTITION BY part) >= 5 AS own FROM free f),   -- a part with too few joins the subject's mixed ones
      placed AS (SELECT z.*, CASE WHEN own THEN part ELSE s.subject END AS name, (row_number() OVER (PARTITION BY CASE WHEN own THEN part ELSE s.subject END ORDER BY md5(id::text)) - 1) / 5 AS set FROM sized z)
      SELECT name, set, array_agg(id) AS ids, jsonb_agg(jsonb_build_object('body', q, 'note', e, 'options', (SELECT jsonb_agg(jsonb_build_object('body', x ->> 'text', 'correct', (x ->> 'correct')::boolean)) FROM jsonb_array_elements(o) x)) ORDER BY md5(id::text)) AS qs
        FROM placed GROUP BY name, set HAVING count(*) = 5 ORDER BY set, name LIMIT greatest(0, p_each - v_here)
    LOOP
      v_title := left(CASE WHEN g.name = s.subject THEN s.subject ELSE s.subject || ': ' || g.name END, 72);
      SELECT count(*) + 1 INTO v_n FROM feed_quiz_table f JOIN share_quiz_table q USING (share_quiz_id) WHERE f.maker = v_owner AND (q.share_quiz_title = v_title OR q.share_quiz_title LIKE replace(replace(v_title, '%', ''), '_', '') || ' %');
      v := _share_insert_quiz(v_owner, v_title || CASE WHEN v_n > 1 OR g.name = s.subject THEN ' ' || v_n ELSE '' END, g.qs, 20, NULL, 5);
      PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, s.feed_topic, s.feed_topic, s.feed_topic, 'en', NULL);
      UPDATE feed_quiz_table SET checked_at = now(), subject = s.subject WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
      UPDATE question_bank_draft_table SET bank_draft_feed = 'used' WHERE bank_draft_id = ANY (g.ids);
      v_made := v_made + 1;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'made', v_made);
END $f$;
REVOKE ALL ON FUNCTION public._find_subjects(text), public._subject_of(text, text), public._feed_taste_subject(uuid, text, numeric), public._feed_taste_quiz(uuid, public.feed_quiz_table, numeric), public._practice_taste(), public._practice_locale(uuid, text), public._feed_fill(int) FROM public, anon, authenticated;
REVOKE ALL ON FUNCTION public.feed_public(text, int, text), public.feed_public_quiz(text, text, text) FROM public;
GRANT EXECUTE ON FUNCTION public.feed_public(text, int, text), public.feed_public_quiz(text, text, text) TO anon, authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
