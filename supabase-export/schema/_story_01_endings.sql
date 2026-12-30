-- _story_01_endings: how many people reached each ending of a story you steer (/story), so an ending can say "7 in 100 people end here".
-- A number only: no person, no address, nothing to look up. The stories themselves are a file on the website (src/lib/story/stories.json).
-- An advert or reel can also open a story now (grow_link_table.goes).
BEGIN;
CREATE TABLE public.story_end_table (
  story text NOT NULL CHECK (story ~ '^[a-z0-9-]{2,40}$'), ending text NOT NULL CHECK (ending ~ '^[a-z0-9-]{1,40}$'),
  bucket smallint NOT NULL, n bigint NOT NULL DEFAULT 0, PRIMARY KEY (story, ending, bucket)   -- sixteen rows each, so a crowd does not queue for one
);
ALTER TABLE public.story_end_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.story_end_table FROM PUBLIC, anon, authenticated;
CREATE FUNCTION public.story_ended(p_story text, p_ending text, p_new boolean DEFAULT false) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF coalesce(p_story, '') !~ '^[a-z0-9-]{2,40}$' OR coalesce(p_ending, '') !~ '^[a-z0-9-]{1,40}$' THEN RETURN '{"status": "Story.none"}'; END IF;
  -- Made-up names can't fill the table: 200 stories' worth of endings is the most it holds.
  IF p_new AND (EXISTS (SELECT 1 FROM story_end_table WHERE story = p_story AND ending = p_ending) OR (SELECT count(*) FROM (SELECT DISTINCT story, ending FROM story_end_table) x) < 2000) THEN
    INSERT INTO story_end_table (story, ending, bucket, n) VALUES (p_story, p_ending, floor(random() * 16)::int, 1) ON CONFLICT (story, ending, bucket) DO UPDATE SET n = story_end_table.n + 1;
  END IF;
  RETURN (SELECT jsonb_build_object('status', 'Story.ok', 'n', coalesce(sum(n) FILTER (WHERE ending = p_ending), 0), 'all', coalesce(sum(n), 0)) FROM story_end_table WHERE story = p_story);
END $f$;
REVOKE ALL ON FUNCTION public.story_ended(text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.story_ended(text, text, boolean) TO anon, authenticated;
ALTER TABLE public.grow_link_table DROP CONSTRAINT grow_link_table_goes_check, ADD CONSTRAINT grow_link_table_goes_check CHECK (goes IN ('/', '/play', '/practise', '/try/quiz', '/tonight', '/story') OR goes ~ '^/story/[a-z0-9-]{2,40}$');
CREATE OR REPLACE FUNCTION public.grow_link_save(p_slug text, p_name text, p_goes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_slug text := lower(btrim(coalesce(p_slug, ''))); v_name text := btrim(coalesce(p_name, ''));
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  IF v_slug !~ '^[a-z0-9][a-z0-9-]{1,29}$' THEN RETURN '{"status": "Grow.bad_slug"}'; END IF;
  IF char_length(v_name) NOT BETWEEN 2 AND 60 OR p_goes IS NULL OR NOT (p_goes IN ('/', '/play', '/practise', '/try/quiz', '/tonight', '/story') OR p_goes ~ '^/story/[a-z0-9-]{2,40}$') THEN RETURN '{"status": "Grow.bad_link"}'; END IF;
  INSERT INTO grow_link_table (slug, name, goes, made_by) VALUES (v_slug, v_name, p_goes, auth.uid()) ON CONFLICT (slug) DO NOTHING;
  IF NOT FOUND THEN RETURN '{"status": "Grow.taken"}'; END IF;
  RETURN jsonb_build_object('status', 'Grow.ok', 'slug', v_slug);
END $function$;
NOTIFY pgrst, 'reload schema';
COMMIT;
