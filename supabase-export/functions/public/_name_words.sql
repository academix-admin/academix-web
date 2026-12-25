-- schema:   public
-- function: _name_words(p_name text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._name_words(p_name text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT coalesce(array_agg(DISTINCT w ORDER BY w), '{}')
    FROM unnest(regexp_split_to_array(upper(coalesce(p_name, '')), '[^A-Z]+')) AS w
   WHERE length(w) >= 2
$function$

