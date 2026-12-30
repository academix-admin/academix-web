-- schema:   public
-- function: story_ended(p_story text, p_ending text, p_new boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.story_ended(p_story text, p_ending text, p_new boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF coalesce(p_story, '') !~ '^[a-z0-9-]{2,40}$' OR coalesce(p_ending, '') !~ '^[a-z0-9-]{1,40}$' THEN RETURN '{"status": "Story.none"}'; END IF;
  -- Made-up names can't fill the table: 200 stories' worth of endings is the most it holds.
  IF p_new AND (EXISTS (SELECT 1 FROM story_end_table WHERE story = p_story AND ending = p_ending) OR (SELECT count(*) FROM (SELECT DISTINCT story, ending FROM story_end_table) x) < 2000) THEN
    INSERT INTO story_end_table (story, ending, bucket, n) VALUES (p_story, p_ending, floor(random() * 16)::int, 1) ON CONFLICT (story, ending, bucket) DO UPDATE SET n = story_end_table.n + 1;
  END IF;
  RETURN (SELECT jsonb_build_object('status', 'Story.ok', 'n', coalesce(sum(n) FILTER (WHERE ending = p_ending), 0), 'all', coalesce(sum(n), 0)) FROM story_end_table WHERE story = p_story);
END $function$

