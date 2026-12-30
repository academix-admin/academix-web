-- schema:   public
-- function: grow_came(p_slug text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.grow_came(p_slug text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  INSERT INTO grow_from_table (users_id, slug, guest) SELECT u.id, l.slug, coalesce(u.is_anonymous, false) FROM auth.users u, grow_link_table l
   WHERE u.id = auth.uid() AND u.created_at > now() - interval '1 day' AND l.slug = lower(p_slug) AND l.ended_at IS NULL
  ON CONFLICT (users_id) DO NOTHING $function$

