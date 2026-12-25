-- schema:   public
-- function: _feed_draft_free(d question_bank_draft_table)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_draft_free(d question_bank_draft_table)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT d.bank_draft_passed AND d.bank_draft_feed IS NULL AND CASE WHEN d.bank_draft_published_question_id IS NULL THEN d.bank_draft_review = 'waiting' AND NOT d.bank_draft_sample
    ELSE EXISTS (SELECT 1 FROM questions_table q WHERE q.questions_id = d.bank_draft_published_question_id AND q.questions_bank = 'practice' AND q.questions_pulled_at IS NULL) END $function$

