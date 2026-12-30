-- schema:   public
-- function: grow_open(p_slug text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.grow_open(p_slug text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  INSERT INTO grow_open_table (slug, day, opens) SELECT slug, current_date, 1 FROM grow_link_table WHERE slug = lower(p_slug) AND ended_at IS NULL
  ON CONFLICT (slug, day) DO UPDATE SET opens = grow_open_table.opens + 1 $function$

