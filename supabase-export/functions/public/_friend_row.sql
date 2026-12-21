-- schema:   public
-- function: _friend_row(p_me uuid, p_other uuid, p_status text, p_requested_by uuid, p_since timestamp with time zone, p_source text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._friend_row(p_me uuid, p_other uuid, p_status text, p_requested_by uuid, p_since timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'users_id', u.users_id,
    'names', u.users_names,
    'username', u.users_username,
    'image', u.users_image,
    'status', p_status,                                  -- active | pending | none
    'incoming', p_status = 'pending' AND p_requested_by <> p_me,
    'since', p_since,
    'source', p_source,
    'invited_by_me', u.users_referred_id = p_me,
    'invited_me', me.users_referred_id = u.users_id,
    'invite_status', CASE WHEN u.users_referred_id = p_me THEN u.users_referred_status END)
  FROM public.users_table u, public.users_table me
  WHERE u.users_id = p_other AND me.users_id = p_me
$function$;
