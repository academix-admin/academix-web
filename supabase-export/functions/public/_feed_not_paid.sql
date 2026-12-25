-- schema:   public
-- function: _feed_not_paid()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_not_paid()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.bank_draft_published_question_id IS NOT NULL AND NEW.bank_draft_feed IS NOT NULL AND OLD.bank_draft_published_question_id IS NULL THEN
    RAISE EXCEPTION 'feed_not_paid: this question is for the free feed' USING errcode = '42501';
  END IF;
  RETURN NEW;
END $function$

