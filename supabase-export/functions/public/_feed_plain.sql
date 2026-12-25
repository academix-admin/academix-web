-- schema:   public
-- function: _feed_plain(p text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_plain(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT btrim(regexp_replace(translate(lower(coalesce(p, '')), 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿẹọṣ', 'aaaaaaceeeeiiiinooooouuuuyyeos'), '[^a-z0-9]+', ' ', 'g')) $function$

