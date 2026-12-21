-- schema:   public
-- function: get_platform_config()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_platform_config()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'vault'
AS $function$
  SELECT coalesce(
           (SELECT jsonb_object_agg(config_key, config_value) FROM public.platform_config_table),
           '{}'::jsonb
         )
         || jsonb_strip_nulls(jsonb_build_object(
              'admin_jwt',
                (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'platform_admin_jwt' LIMIT 1),
              'scheduler_bearer_token',
                (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'platform_scheduler_bearer_token' LIMIT 1)
            ));
$function$

