-- schema:   public
-- function: _may(p_job text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._may(p_job text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT auth.uid() IS NOT NULL AND (_is_examiner(auth.uid()) OR (_signed_by('otp') AND EXISTS (
    SELECT 1 FROM staff_table s JOIN staff_pass_table p USING (users_id) WHERE s.users_id = auth.uid() AND s.active AND p_job = ANY (s.jobs) AND p.password_at > now() - interval '12 hours'))) $function$

