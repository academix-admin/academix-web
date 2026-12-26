-- schema:   public
-- function: _may_see_answer(p_question uuid, p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._may_see_answer(p_question uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.questions_table q, jsonb_each_text(q.questions_created_by) c WHERE q.questions_id = p_question AND c.value = p_user::text)
      OR EXISTS (SELECT 1 FROM public.users_table u JOIN public.roles_table r ON r.roles_id = u.roles_id WHERE u.users_id = p_user AND r.roles_checker IN ('Roles.reviewer', 'Roles.academix_reviewer'));
$function$

