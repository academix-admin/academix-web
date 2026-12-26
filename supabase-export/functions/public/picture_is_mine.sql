-- schema:   public
-- function: picture_is_mine(p_url text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.picture_is_mine(p_url text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT coalesce(p_url ~ ('^https://iewqfmkngcgayxbbnpiz[.]supabase[.]co/storage/v1/object/public/pictures/' || auth.uid()::text || '/[0-9a-f-]{36}[.](jpg|webp|png)$'), false) $function$

