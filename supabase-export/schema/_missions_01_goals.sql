-- _missions_01_goals: missions and medals like a real game (owner, 28 Dec 2026). There was one mission and one achievement, both behind a
-- paid game. Now: first steps, three missions a day, three a week, and medals in bronze, silver, gold and diamond.
-- They pay stars, never play credit: free play that pays would pay whoever opens the most accounts (ACADEMIX_PLAN 5.4g, 5.4m).
-- Everything is counted from the records of what a person did, so nothing can be missed and what they did before today counts.
-- Rollback: _missions_01_goals.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE TABLE IF NOT EXISTS public.goal_table (
  goal_key    text PRIMARY KEY,
  kind        text NOT NULL CHECK (kind IN ('start', 'day', 'week', 'badge')),
  slot        smallint NOT NULL,                              -- day and week: one goal of each line is on; else its place
  rank        smallint NOT NULL,
  fact        text NOT NULL,                                  -- what is counted, a key of _goal_facts
  steps       int[] NOT NULL,                                 -- how many; four for a medal
  stars       int[] NOT NULL,
  picture     text NOT NULL,
  go          text NOT NULL DEFAULT '',                       -- where to do it: feed, make, friends, profile, games, hunts
  needs_games boolean NOT NULL DEFAULT false,                 -- only where paid games are open
  secret      boolean NOT NULL DEFAULT false,                 -- no name until it is won
  words       jsonb NOT NULL,
  active      boolean NOT NULL DEFAULT true,
  CHECK (cardinality(steps) = cardinality(stars) AND cardinality(steps) = CASE WHEN kind = 'badge' THEN 4 ELSE 1 END)
);
-- What a person has collected. period: the day, the Monday of the week, or 2000-01-01 for what is won once.
CREATE TABLE IF NOT EXISTS public.goal_done_table (
  users_id uuid NOT NULL REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  goal_key text NOT NULL REFERENCES public.goal_table(goal_key),
  period   date NOT NULL,
  tier     smallint NOT NULL,
  stars    int NOT NULL,
  got_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (users_id, period, goal_key, tier)
);
ALTER TABLE public.goal_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.goal_done_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.goal_table, public.goal_done_table FROM PUBLIC, anon, authenticated;

INSERT INTO public.goal_table (goal_key, kind, slot, rank, fact, steps, stars, picture, go, needs_games, secret, words) VALUES
  ('s_answer', 'start', 1, 1, 'answers', '{1}', '{10}', 'bolt', 'feed', false, false, '{"en": {"title": "First answer", "line": "Answer one question."}, "fr": {"title": "Première réponse", "line": "Répondez à une question."}}'),
  ('s_right', 'start', 2, 2, 'right', '{10}', '{20}', 'target', 'feed', false, false, '{"en": {"title": "Getting warm", "line": "Get 10 questions right."}, "fr": {"title": "Ça chauffe", "line": "Trouvez 10 bonnes réponses."}}'),
  ('s_round', 'start', 3, 3, 'rounds', '{1}', '{20}', 'flag', 'feed', false, false, '{"en": {"title": "The whole quiz", "line": "Play one quiz to the end."}, "fr": {"title": "Le quiz entier", "line": "Jouez un quiz jusqu’au bout."}}'),
  ('s_photo', 'start', 4, 4, 'photo', '{1}', '{10}', 'face', 'profile', false, false, '{"en": {"title": "Show your face", "line": "Add your picture."}, "fr": {"title": "Montrez-vous", "line": "Ajoutez votre photo."}}'),
  ('s_friend', 'start', 5, 5, 'friends', '{1}', '{20}', 'friends', 'friends', false, false, '{"en": {"title": "Bring company", "line": "Add one friend."}, "fr": {"title": "En bonne compagnie", "line": "Ajoutez un ami."}}'),
  ('s_make', 'start', 6, 6, 'made', '{1}', '{30}', 'pen', 'make', false, false, '{"en": {"title": "Your own quiz", "line": "Make a quiz of your own."}, "fr": {"title": "Votre propre quiz", "line": "Créez votre quiz."}}'),
  ('s_back', 'start', 7, 7, 'days', '{2}', '{20}', 'flame', '', false, false, '{"en": {"title": "Back again", "line": "Come back on another day."}, "fr": {"title": "De retour", "line": "Revenez un autre jour."}}'),
  ('d_right10', 'day', 1, 8, 'right', '{10}', '{10}', 'target', 'feed', false, false, '{"en": {"title": "Ten right", "line": "Get 10 questions right."}, "fr": {"title": "Dix bonnes réponses", "line": "Trouvez 10 bonnes réponses."}}'),
  ('d_topics3', 'day', 1, 9, 'topics', '{3}', '{10}', 'compass', 'feed', false, false, '{"en": {"title": "Mix it up", "line": "Answer questions on 3 topics."}, "fr": {"title": "Variez", "line": "Répondez sur 3 sujets."}}'),
  ('d_answers20', 'day', 1, 10, 'answers', '{20}', '{10}', 'bolt', 'feed', false, false, '{"en": {"title": "Keep going", "line": "Answer 20 questions."}, "fr": {"title": "Continuez", "line": "Répondez à 20 questions."}}'),
  ('d_right15', 'day', 1, 11, 'right', '{15}', '{15}', 'target', 'feed', false, false, '{"en": {"title": "On a roll", "line": "Get 15 questions right."}, "fr": {"title": "En pleine forme", "line": "Trouvez 15 bonnes réponses."}}'),
  ('d_topics4', 'day', 1, 12, 'topics', '{4}', '{15}', 'compass', 'feed', false, false, '{"en": {"title": "All-rounder", "line": "Answer questions on 4 topics."}, "fr": {"title": "Touche-à-tout", "line": "Répondez sur 4 sujets."}}'),
  ('d_round1', 'day', 2, 13, 'rounds', '{1}', '{10}', 'flag', 'feed', false, false, '{"en": {"title": "To the end", "line": "Play one quiz to the end."}, "fr": {"title": "Jusqu’au bout", "line": "Jouez un quiz jusqu’au bout."}}'),
  ('d_perfect1', 'day', 2, 14, 'perfect', '{1}', '{20}', 'gem', 'feed', false, false, '{"en": {"title": "No mistakes", "line": "Get a whole quiz right."}, "fr": {"title": "Sans faute", "line": "Un quiz entier sans erreur."}}'),
  ('d_rounds2', 'day', 2, 15, 'rounds', '{2}', '{15}', 'flag', 'feed', false, false, '{"en": {"title": "Double up", "line": "Play 2 quizzes to the end."}, "fr": {"title": "Doublé", "line": "Jouez 2 quiz jusqu’au bout."}}'),
  ('d_rounds3', 'day', 2, 16, 'rounds', '{3}', '{20}', 'flag', 'feed', false, false, '{"en": {"title": "Hat-trick", "line": "Play 3 quizzes to the end."}, "fr": {"title": "Le triplé", "line": "Jouez 3 quiz jusqu’au bout."}}'),
  ('d_like3', 'day', 3, 17, 'liked', '{3}', '{10}', 'heart', 'feed', false, false, '{"en": {"title": "Show some love", "line": "Like 3 quizzes."}, "fr": {"title": "Un peu d’amour", "line": "Aimez 3 quiz."}}'),
  ('d_share1', 'day', 3, 18, 'shared', '{1}', '{10}', 'send', 'feed', false, false, '{"en": {"title": "Pass it on", "line": "Share a quiz with someone."}, "fr": {"title": "Faites passer", "line": "Partagez un quiz."}}'),
  ('d_make1', 'day', 3, 19, 'made', '{1}', '{15}', 'pen', 'make', false, false, '{"en": {"title": "Quiz of the day", "line": "Make a quiz."}, "fr": {"title": "Quiz du jour", "line": "Créez un quiz."}}'),
  ('d_all', 'day', 4, 20, 'all', '{3}', '{20}', 'chest', '', false, false, '{"en": {"title": "Clean sweep", "line": "Finish all three today."}, "fr": {"title": "Carton plein", "line": "Finissez les trois aujourd’hui."}}'),
  ('w_right60', 'week', 1, 21, 'right', '{60}', '{40}', 'target', 'feed', false, false, '{"en": {"title": "Sixty right", "line": "Get 60 questions right."}, "fr": {"title": "Soixante bonnes réponses", "line": "Trouvez 60 bonnes réponses."}}'),
  ('w_topics8', 'week', 1, 22, 'topics', '{8}', '{40}', 'compass', 'feed', false, false, '{"en": {"title": "Eight topics", "line": "Answer questions on 8 topics."}, "fr": {"title": "Huit sujets", "line": "Répondez sur 8 sujets."}}'),
  ('w_answers120', 'week', 1, 23, 'answers', '{120}', '{40}', 'bolt', 'feed', false, false, '{"en": {"title": "Big appetite", "line": "Answer 120 questions."}, "fr": {"title": "Grand appétit", "line": "Répondez à 120 questions."}}'),
  ('w_days5', 'week', 2, 24, 'days', '{5}', '{40}', 'flame', '', false, false, '{"en": {"title": "Five days", "line": "Come on 5 days this week."}, "fr": {"title": "Cinq jours", "line": "Venez 5 jours cette semaine."}}'),
  ('w_rounds5', 'week', 2, 25, 'rounds', '{5}', '{40}', 'flag', 'feed', false, false, '{"en": {"title": "Five quizzes", "line": "Play 5 quizzes to the end."}, "fr": {"title": "Cinq quiz", "line": "Jouez 5 quiz jusqu’au bout."}}'),
  ('w_perfect3', 'week', 2, 26, 'perfect', '{3}', '{60}', 'gem', 'feed', false, false, '{"en": {"title": "Three times perfect", "line": "Get 3 whole quizzes right."}, "fr": {"title": "Trois sans-faute", "line": "Trois quiz entiers sans erreur."}}'),
  ('w_rounds8', 'week', 2, 27, 'rounds', '{8}', '{60}', 'flag', 'feed', false, false, '{"en": {"title": "Quiz week", "line": "Play 8 quizzes to the end."}, "fr": {"title": "Semaine quiz", "line": "Jouez 8 quiz jusqu’au bout."}}'),
  ('w_make2', 'week', 3, 28, 'made', '{2}', '{40}', 'pen', 'make', false, false, '{"en": {"title": "Two of yours", "line": "Make 2 quizzes."}, "fr": {"title": "Deux à vous", "line": "Créez 2 quiz."}}'),
  ('w_friend1', 'week', 3, 29, 'friends', '{1}', '{40}', 'friends', 'friends', false, false, '{"en": {"title": "New friend", "line": "Add a new friend."}, "fr": {"title": "Nouvel ami", "line": "Ajoutez un nouvel ami."}}'),
  ('w_like10', 'week', 3, 30, 'liked', '{10}', '{40}', 'heart', 'feed', false, false, '{"en": {"title": "Good taste", "line": "Like 10 quizzes."}, "fr": {"title": "Bon goût", "line": "Aimez 10 quiz."}}'),
  ('w_share3', 'week', 3, 31, 'shared', '{3}', '{40}', 'send', 'feed', false, false, '{"en": {"title": "Spread the word", "line": "Share 3 quizzes."}, "fr": {"title": "Passez le mot", "line": "Partagez 3 quiz."}}'),
  ('w_plays10', 'week', 3, 32, 'plays', '{10}', '{60}', 'crowd', 'make', false, false, '{"en": {"title": "Small crowd", "line": "Have your quizzes played 10 times."}, "fr": {"title": "Petit public", "line": "Faites jouer vos quiz 10 fois."}}'),
  ('b_right', 'badge', 1, 33, 'right', '{25,250,1000,5000}', '{20,50,120,300}', 'target', 'feed', false, false, '{"en": {"title": "Sharp mind", "line": "Questions right"}, "fr": {"title": "Esprit vif", "line": "Bonnes réponses"}}'),
  ('b_days', 'badge', 2, 34, 'days', '{3,14,60,200}', '{20,50,120,300}', 'flame', '', false, false, '{"en": {"title": "Always here", "line": "Days you came"}, "fr": {"title": "Toujours là", "line": "Jours de présence"}}'),
  ('b_perfect', 'badge', 3, 35, 'perfect', '{1,10,50,200}', '{20,50,120,300}', 'gem', 'feed', false, false, '{"en": {"title": "Flawless", "line": "Quizzes with every answer right"}, "fr": {"title": "Sans faute", "line": "Quiz sans erreur"}}'),
  ('b_rounds', 'badge', 4, 36, 'rounds', '{3,25,100,400}', '{20,50,120,300}', 'flag', 'feed', false, false, '{"en": {"title": "Finisher", "line": "Quizzes played to the end"}, "fr": {"title": "Jusqu’au bout", "line": "Quiz joués jusqu’au bout"}}'),
  ('b_topics', 'badge', 5, 37, 'topics', '{3,8,15,30}', '{20,50,120,300}', 'compass', 'feed', false, false, '{"en": {"title": "Explorer", "line": "Topics you have played"}, "fr": {"title": "Explorateur", "line": "Sujets joués"}}'),
  ('b_made', 'badge', 6, 38, 'made', '{1,5,20,60}', '{20,50,120,300}', 'pen', 'make', false, false, '{"en": {"title": "Quiz maker", "line": "Quizzes you made"}, "fr": {"title": "Créateur de quiz", "line": "Quiz créés"}}'),
  ('b_plays', 'badge', 7, 39, 'plays', '{10,100,1000,10000}', '{20,50,120,300}', 'crowd', 'make', false, false, '{"en": {"title": "Crowd puller", "line": "Times your quizzes were played"}, "fr": {"title": "Attire les foules", "line": "Parties sur vos quiz"}}'),
  ('b_likes', 'badge', 8, 40, 'likes', '{5,50,500,5000}', '{20,50,120,300}', 'heart', 'make', false, false, '{"en": {"title": "Well liked", "line": "Likes on your quizzes"}, "fr": {"title": "Très apprécié", "line": "J’aime sur vos quiz"}}'),
  ('b_friends', 'badge', 9, 41, 'friends', '{1,5,20,50}', '{20,50,120,300}', 'friends', 'friends', false, false, '{"en": {"title": "Good company", "line": "Friends"}, "fr": {"title": "Bonne compagnie", "line": "Amis"}}'),
  ('b_brought', 'badge', 10, 42, 'brought', '{1,5,20,100}', '{20,50,120,300}', 'send', 'friends', false, false, '{"en": {"title": "Connector", "line": "People you brought to Academix"}, "fr": {"title": "Connecteur", "line": "Personnes amenées sur Academix"}}'),
  ('b_games', 'badge', 11, 43, 'games', '{1,10,50,200}', '{20,50,120,300}', 'bolt', 'games', true, false, '{"en": {"title": "Contender", "line": "Games with an entry"}, "fr": {"title": "Challenger", "line": "Parties avec mise"}}'),
  ('b_tops', 'badge', 12, 44, 'tops', '{1,5,20,100}', '{20,50,120,300}', 'crown', 'games', true, false, '{"en": {"title": "Top table", "line": "Finishes in the top group"}, "fr": {"title": "Table d’honneur", "line": "Fois dans le meilleur groupe"}}'),
  ('b_hunts', 'badge', 13, 45, 'hunts', '{1,3,10,25}', '{20,50,120,300}', 'key', 'hunts', true, false, '{"en": {"title": "Treasure hunter", "line": "Hidden codes you found"}, "fr": {"title": "Chasseur de trésor", "line": "Codes cachés trouvés"}}'),
  ('b_early', 'badge', 14, 46, 'early', '{1,5,20,60}', '{20,50,120,300}', 'sun', 'feed', false, true, '{"en": {"title": "Early bird", "line": "Days you answered before 7 in the morning"}, "fr": {"title": "Lève-tôt", "line": "Jours où vous avez répondu avant 7 h"}}'),
  ('b_night', 'badge', 15, 47, 'night', '{1,5,20,60}', '{20,50,120,300}', 'moon', 'feed', false, true, '{"en": {"title": "Night owl", "line": "Days you answered after midnight"}, "fr": {"title": "Oiseau de nuit", "line": "Jours où vous avez répondu après minuit"}}')
ON CONFLICT (goal_key) DO NOTHING;

-- What one person did from p_from on (NULL: ever). Every line reads one person's rows through an index.
CREATE OR REPLACE FUNCTION public._goal_facts(p_user uuid, p_from timestamptz)
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH since AS (SELECT coalesce(p_from, '2000-01-01'::timestamptz) AS t),
  feed AS (SELECT s.answered_at AS at, s.was_right, f.feed_topic FROM feed_seen_table s LEFT JOIN feed_quiz_table f USING (share_quiz_id), since
            WHERE s.users_id = p_user AND s.answered_at >= since.t AND s.seen_at >= since.t),
  practice AS (SELECT r.finished_at AS at, r.answered, r.correct, r.topics_id::text AS topic, r.correct = cardinality(r.questions) AS perfect FROM practice_round_table r, since
                WHERE r.users_id = p_user AND r.finished_at >= since.t),
  whole AS (SELECT a.share_attempt_done AS at, a.share_attempt_correct AS correct, cardinality(a.share_attempt_order) AS n, f.feed_topic FROM share_attempt_table a JOIN share_quiz_table q USING (share_quiz_id) LEFT JOIN feed_quiz_table f USING (share_quiz_id), since
             WHERE a.share_attempt_player = p_user AND a.share_attempt_done >= since.t AND q.share_quiz_owner <> p_user),
  times AS (SELECT DISTINCT (at AT TIME ZONE 'Africa/Lagos')::date AS d, extract(hour FROM at AT TIME ZONE 'Africa/Lagos') AS h FROM feed)
  SELECT jsonb_build_object(
    'answers', (SELECT count(*) FROM feed) + (SELECT coalesce(sum(answered), 0) FROM practice) + (SELECT coalesce(sum(n), 0) FROM whole),
    'right', (SELECT count(*) FROM feed WHERE was_right) + (SELECT coalesce(sum(correct), 0) FROM practice) + (SELECT coalesce(sum(correct), 0) FROM whole),
    'topics', (SELECT count(*) FROM (SELECT feed_topic FROM feed WHERE feed_topic IS NOT NULL UNION SELECT feed_topic FROM whole WHERE feed_topic IS NOT NULL UNION SELECT topic FROM practice) x),
    'rounds', (SELECT count(*) FROM practice) + (SELECT count(*) FROM whole),
    'perfect', (SELECT count(*) FROM practice WHERE perfect) + (SELECT count(*) FROM whole WHERE correct = n AND n > 0),
    'made', (SELECT count(*) FROM share_quiz_table, since WHERE share_quiz_owner = p_user AND share_quiz_created_at >= since.t),
    'plays', CASE WHEN p_from IS NULL THEN (SELECT coalesce(sum(share_quiz_plays), 0) FROM share_quiz_table WHERE share_quiz_owner = p_user)
                  ELSE (SELECT count(*) FROM share_quiz_table q JOIN share_attempt_table a USING (share_quiz_id) WHERE q.share_quiz_owner = p_user AND a.share_attempt_player <> p_user AND a.share_attempt_started >= p_from) END,
    'liked', (SELECT count(*) FROM feed_mark_table, since WHERE users_id = p_user AND kind = 'like' AND created_at >= since.t),
    'shared', (SELECT count(*) FROM feed_mark_table, since WHERE users_id = p_user AND kind = 'share' AND created_at >= since.t),
    'days', (SELECT count(DISTINCT streak_date) FROM daily_streaks_table, since WHERE users_id = p_user AND streak_date >= (since.t AT TIME ZONE 'Africa/Lagos')::date),
    'friends', (SELECT count(*) FROM friend_table, since WHERE (friend_low = p_user OR friend_high = p_user) AND friend_status = 'active' AND coalesce(friend_since, friend_created) >= since.t),
    'early', (SELECT count(DISTINCT d) FROM times WHERE h BETWEEN 4 AND 6), 'night', (SELECT count(DISTINCT d) FROM times WHERE h BETWEEN 0 AND 3))
  || CASE WHEN p_from IS NOT NULL THEN '{}'::jsonb ELSE jsonb_build_object(
    'photo', (SELECT count(*) FROM users_table WHERE users_id = p_user AND coalesce(users_image, '') <> ''),
    'likes', (SELECT coalesce(sum(likes), 0) FROM feed_quiz_table WHERE maker = p_user),
    'brought', (SELECT count(*) FROM users_table WHERE users_referred_id = p_user),
    'games', (SELECT count(*) FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE m.users_id = p_user AND p.pools_completed_at IS NOT NULL),
    'tops', (SELECT count(*) FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE m.users_id = p_user AND p.pools_completed_at IS NOT NULL AND m.pools_members_category = 'Position.top'),
    'hunts', (SELECT count(*) FROM hunt_find_table WHERE users_id = p_user)) END
$f$;

-- Every goal that is on for this person now, with how far they are. The day and the week turn at midnight in Lagos.
CREATE OR REPLACE FUNCTION public._goals_now(p_user uuid)
 RETURNS TABLE (goal_key text, kind text, rank smallint, period date, steps int[], stars int[], picture text, go text, secret boolean, words jsonb, have int, reached int, got int)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
#variable_conflict use_column
DECLARE v_day date := (now() AT TIME ZONE 'Africa/Lagos')::date; v_week date := date_trunc('week', now() AT TIME ZONE 'Africa/Lagos')::date; v_once date := '2000-01-01';
  f_ever jsonb := _goal_facts(p_user, NULL); f_day jsonb := _goal_facts(p_user, v_day::timestamp AT TIME ZONE 'Africa/Lagos'); f_week jsonb := _goal_facts(p_user, v_week::timestamp AT TIME ZONE 'Africa/Lagos');
  v_games boolean := _share_is_adult(p_user) AND _open_here('Features.quiz_taking', p_user, (SELECT lower(c.country_two_iso_code) FROM users_table u JOIN country_table c USING (country_id) WHERE u.users_id = p_user));
BEGIN
  RETURN QUERY
  WITH turn AS (   -- its place in its line, so a line gives a different one each day and never the same two days running
    SELECT g.*, row_number() OVER (PARTITION BY g.kind, g.slot ORDER BY g.rank) - 1 AS i, count(*) OVER (PARTITION BY g.kind, g.slot) AS n FROM goal_table g WHERE g.active),
  live AS (
    SELECT t.*, CASE t.kind WHEN 'day' THEN v_day WHEN 'week' THEN v_week ELSE v_once END AS per,
           coalesce((CASE t.kind WHEN 'day' THEN f_day WHEN 'week' THEN f_week ELSE f_ever END ->> t.fact)::int, 0) AS had
      FROM turn t WHERE t.kind IN ('start', 'badge') OR (t.kind = 'day' AND (v_day - DATE '2026-01-01') % t.n = t.i) OR (t.kind = 'week' AND ((v_week - DATE '2025-12-29') / 7) % t.n = t.i)),
  counted AS (
    SELECT l.*, CASE WHEN l.fact = 'all' THEN (SELECT count(*)::int FROM live o WHERE o.kind = l.kind AND o.fact <> 'all' AND o.had >= o.steps[1]) ELSE l.had END AS h FROM live l),
  -- What was collected stays collected, even if the count falls (a like taken back, a friend gone).
  done AS (SELECT c.*, coalesce((SELECT max(d.tier)::int FROM goal_done_table d WHERE d.users_id = p_user AND d.period = c.per AND d.goal_key = c.goal_key), 0) AS g FROM counted c)
  SELECT d.goal_key, d.kind, d.rank, d.per, d.steps, d.stars, d.picture, d.go, d.secret, d.words, d.h,
         greatest(d.g, (SELECT count(*)::int FROM unnest(d.steps) s WHERE d.h >= s)), d.g
    FROM done d WHERE NOT d.needs_games OR v_games OR d.h > 0 ORDER BY d.rank;
END $f$;

CREATE OR REPLACE FUNCTION public.goals_mine(p_locale text DEFAULT 'en')
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_me uuid := auth.uid(); v_today timestamp := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos'); r jsonb;
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Goals.sign_in'); END IF;
  SELECT jsonb_build_object('status', 'Goals.ok', 'now', now(), 'day_ends', (v_today + interval '1 day') AT TIME ZONE 'Africa/Lagos',
      'week_ends', (date_trunc('week', v_today) + interval '7 days') AT TIME ZONE 'Africa/Lagos',
      'stars', (SELECT coalesce(sum(stars), 0) FROM goal_done_table WHERE users_id = v_me),
      'goals', coalesce(jsonb_agg(jsonb_build_object('key', g.goal_key, 'kind', g.kind, 'steps', g.steps, 'stars', g.stars, 'go', g.go, 'have', g.have, 'reached', g.reached, 'got', g.got,
        'picture', CASE WHEN g.secret AND g.reached = 0 THEN 'secret' ELSE g.picture END, 'secret', g.secret AND g.reached = 0,
        'title', CASE WHEN g.secret AND g.reached = 0 THEN NULL ELSE coalesce(g.words->p_locale, g.words->'en')->>'title' END,
        'line', CASE WHEN g.secret AND g.reached = 0 THEN NULL ELSE coalesce(g.words->p_locale, g.words->'en')->>'line' END) ORDER BY g.rank), '[]'))
    INTO r FROM _goals_now(v_me) g;
  RETURN r;
END $f$;

-- Collects everything reached and not yet collected: one goal, or all of them with no key. Safe to send twice.
CREATE OR REPLACE FUNCTION public.goal_collect(p_key text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_me uuid := auth.uid(); v_add int; v_keys jsonb;
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Goals.sign_in'); END IF;
  WITH put AS (
    INSERT INTO goal_done_table (users_id, goal_key, period, tier, stars)
    SELECT v_me, g.goal_key, g.period, t, g.stars[t] FROM _goals_now(v_me) g, generate_series(g.got + 1, g.reached) t WHERE p_key IS NULL OR g.goal_key = p_key
    ON CONFLICT DO NOTHING RETURNING goal_key, stars)
  SELECT coalesce(sum(stars), 0), coalesce(jsonb_agg(DISTINCT goal_key), '[]') INTO v_add, v_keys FROM put;
  RETURN jsonb_build_object('status', CASE WHEN v_add > 0 THEN 'Goals.ok' ELSE 'Goals.nothing' END, 'added', v_add, 'keys', v_keys,
    'stars', (SELECT coalesce(sum(stars), 0) FROM goal_done_table WHERE users_id = v_me));
END $f$;

REVOKE ALL ON FUNCTION public._goal_facts(uuid, timestamptz), public._goals_now(uuid), public.goals_mine(text), public.goal_collect(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.goals_mine(text), public.goal_collect(text) TO authenticated;
-- Two counts had no index to read by.
CREATE INDEX IF NOT EXISTS users_referred_idx ON public.users_table (users_referred_id) WHERE users_referred_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS hunt_find_user_idx ON public.hunt_find_table (users_id);
CREATE INDEX IF NOT EXISTS share_attempt_player_done_idx ON public.share_attempt_table (share_attempt_player, share_attempt_done);
COMMIT;
NOTIFY pgrst, 'reload schema';
