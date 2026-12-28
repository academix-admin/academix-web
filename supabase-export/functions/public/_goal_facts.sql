-- schema:   public
-- function: _goal_facts(p_user uuid, p_from timestamp with time zone)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._goal_facts(p_user uuid, p_from timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$

