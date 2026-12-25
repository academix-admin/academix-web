-- schema:   public
-- function: feed_sync(p_events jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_sync(p_events jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN PERFORM _feed_take_events(_share_account(), p_events); RETURN '{"status": "Feed.ok"}'; END $function$

