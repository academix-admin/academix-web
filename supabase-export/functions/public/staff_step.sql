-- schema:   public
-- function: staff_step()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.staff_step()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v uuid := auth.uid();
BEGIN
  IF v IS NULL OR NOT (_is_help_agent(v) OR EXISTS (SELECT 1 FROM staff_table WHERE users_id = v AND active)) THEN RETURN '{"status": "Staff.not_allowed"}'; END IF;
  IF NOT _signed_by('password') THEN RETURN '{"status": "Staff.password_needed"}'; END IF;
  INSERT INTO staff_pass_table VALUES (v, now()) ON CONFLICT (users_id) DO UPDATE SET password_at = now();
  RETURN '{"status": "Staff.ok"}';
END $function$

