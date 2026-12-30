BEGIN;
DROP FUNCTION public.story_ended(text, text, boolean); DROP TABLE public.story_end_table;
DELETE FROM public.grow_link_table WHERE goes LIKE '/story%';
ALTER TABLE public.grow_link_table DROP CONSTRAINT grow_link_table_goes_check, ADD CONSTRAINT grow_link_table_goes_check CHECK (goes IN ('/', '/play', '/practise', '/try/quiz', '/tonight'));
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
  IF char_length(v_name) NOT BETWEEN 2 AND 60 OR p_goes IS NULL OR p_goes NOT IN ('/', '/play', '/practise', '/try/quiz', '/tonight') THEN RETURN '{"status": "Grow.bad_link"}'; END IF;
  INSERT INTO grow_link_table (slug, name, goes, made_by) VALUES (v_slug, v_name, p_goes, auth.uid()) ON CONFLICT (slug) DO NOTHING;
  IF NOT FOUND THEN RETURN '{"status": "Grow.taken"}'; END IF;
  RETURN jsonb_build_object('status', 'Grow.ok', 'slug', v_slug);
END $function$;
NOTIFY pgrst, 'reload schema';
COMMIT;
