-- schema:   public
-- function: _reel_worker(p_key text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._reel_worker(p_key text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT char_length(coalesce(p_key, '')) >= 32 AND EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name = 'reel_worker_key' AND decrypted_secret = p_key) $function$

