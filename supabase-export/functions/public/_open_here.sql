-- schema:   public
-- function: _open_here(p_feature text, p_user uuid, p_country text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._open_here(p_feature text, p_user uuid, p_country text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT coalesce((SELECT ft.features_active
      AND (p_country IS NULL OR coalesce((SELECT value FROM decontrol(ft.country_control, p_country, 'en', ARRAY['default']::text[], true)), false))
      AND (u.age IS NULL OR coalesce((SELECT value FROM decontrol(ft.age_control, u.age, 'en', ARRAY['default']::text[], true)), false))
      AND (u.sex IS NULL OR coalesce((SELECT value FROM decontrol(ft.gender_control, u.sex, 'en', ARRAY['default']::text[], true)), false))
    FROM features_table ft
    LEFT JOIN (SELECT _user_age(users_id)::text AS age, CASE WHEN users_sex = 'Gender.male' THEN 'm' ELSE 'f' END AS sex FROM users_table WHERE users_id = p_user) u ON true
   WHERE ft.features_checker = p_feature LIMIT 1), false)
$function$

