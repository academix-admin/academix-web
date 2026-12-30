-- schema:   public
-- function: _reel_put(p jsonb, p_by uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._reel_put(p jsonb, p_by uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO reel_table (reel, title, kind, caption, goes, video, cover, seconds, bytes, made_by)
  VALUES (lower(btrim(p ->> 'reel')), btrim(p ->> 'title'), p ->> 'kind', btrim(coalesce(p ->> 'caption', '')), nullif(p ->> 'goes', ''), p ->> 'video', p ->> 'cover', (p ->> 'seconds')::numeric, (p ->> 'bytes')::bigint, p_by)
  ON CONFLICT (reel) DO UPDATE SET title = excluded.title, kind = excluded.kind, caption = excluded.caption, goes = excluded.goes, video = excluded.video, cover = excluded.cover, seconds = excluded.seconds, bytes = excluded.bytes, gone_at = NULL;
  RETURN '{"status": "Reel.ok"}';
EXCEPTION WHEN check_violation OR not_null_violation OR invalid_text_representation OR numeric_value_out_of_range THEN RETURN '{"status": "Reel.bad"}';
END $function$

