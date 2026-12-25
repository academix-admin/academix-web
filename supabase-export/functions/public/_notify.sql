-- schema:   public
-- function: _notify(p_user uuid, p_kind text, p_once text, p_facts jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._notify(p_user uuid, p_kind text, p_once text, p_facts jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF p_user IS NULL THEN RETURN; END IF;
  INSERT INTO public.notification_table (users_id, kind, once_key, facts) VALUES (p_user, p_kind, p_once, coalesce(p_facts, '{}'::jsonb))
  ON CONFLICT (users_id, once_key) DO NOTHING;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify %: %', p_kind, SQLERRM;
END $function$

