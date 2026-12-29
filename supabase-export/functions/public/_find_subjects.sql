-- schema:   public
-- function: _find_subjects(p_text text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._find_subjects(p_text text)
 RETURNS TABLE(subject text, topics_id uuid, score real)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  WITH w AS (SELECT DISTINCT x FROM unnest(string_to_array(_feed_plain(left(p_text, 80)), ' ')) x WHERE length(x) > 1
      AND x NOT IN ('the', 'of', 'in', 'is', 'to', 'for', 'and', 'on', 'my', 'about', 'quiz', 'quizzes', 'question', 'questions', 'past', 'exam', 'exams', 'test', 'practice', 'practise', 'topic', 'le', 'la', 'les', 'de', 'des', 'du', 'et', 'sur', 'un', 'une') LIMIT 6),
  hit AS (SELECT s.subject, s.topics_id, w.x, greatest(word_similarity(w.x, s.names) * 2, word_similarity(w.x, s.words) * 1.4) AS o,
                 greatest(word_similarity(w.x, s.names), word_similarity(w.x, s.words)) AS near FROM subject_table s CROSS JOIN w),
  each AS (SELECT h.subject, h.topics_id, sum(h.o)::real AS score, min(h.near) AS near, bool_and(length(h.x) >= 5) AS long FROM hit h GROUP BY 1, 2)
  -- A letter wrong in the middle ("phisics") scores lower, so such a match counts only for longer words and when nothing fits better.
  SELECT e.subject, e.topics_id, e.score FROM each e WHERE e.near >= 0.6 OR (e.near >= 0.42 AND e.long AND NOT EXISTS (SELECT 1 FROM each x WHERE x.near >= 0.6))
   ORDER BY e.score DESC, length(e.subject), 1 LIMIT 12 $function$

