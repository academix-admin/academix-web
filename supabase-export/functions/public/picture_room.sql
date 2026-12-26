-- schema:   public
-- function: picture_room()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.picture_room()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT count(*) < 40 FROM storage.objects o
   WHERE o.bucket_id = 'pictures' AND o.name ~>=~ (auth.uid()::text || '/') AND o.name ~<~ (auth.uid()::text || '0')
     AND o.created_at > now() - interval '1 day' $function$

