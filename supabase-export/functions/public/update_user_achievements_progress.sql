-- schema:   public
-- function: update_user_achievements_progress(p_user_id uuid, p_progress_data jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.update_user_achievements_progress(p_user_id uuid, p_progress_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_02: the caller check, then the logic in apply_achievements_progress (unchanged).
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN public.apply_achievements_progress(p_user_id, p_progress_data);
END;
$function$

