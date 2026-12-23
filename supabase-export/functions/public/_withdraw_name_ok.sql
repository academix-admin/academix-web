-- schema:   public
-- function: _withdraw_name_ok(p_user_names text, p_account_name text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._withdraw_name_ok(p_user_names text, p_account_name text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT cardinality(public._name_words(p_user_names)) > 0
     AND public._name_words(p_user_names) <@ regexp_split_to_array(upper(coalesce(p_account_name, '')), '[^A-Z]+')
$function$;
