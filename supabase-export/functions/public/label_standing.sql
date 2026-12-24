-- schema:   public
-- function: label_standing()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.label_standing()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('status', 'Label.ok', 'standing', public._label_standing(auth.uid()), 'pot', public._credit_pot_left('labelling'))
$function$;
