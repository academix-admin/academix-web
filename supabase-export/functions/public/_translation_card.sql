-- schema:   public
-- function: _translation_card(p_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translation_card(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object('translation_id', t.translation_id, 'kind', t.kind, 'from', t.from_code, 'into', t.into_code, 'state', t.state, 'reason', t.reason, 'words', t.words)
         || jsonb_build_object('source', public._translation_source(t.kind, t.content_id, t.from_code),
              'from_name', (SELECT coalesce(l.language_identity ->> t.into_code, l.language_identity ->> 'en') FROM public.language_table l WHERE lower(l.language_code) = t.from_code LIMIT 1),
              'into_name', (SELECT coalesce(l.language_identity ->> t.into_code, l.language_identity ->> 'en') FROM public.language_table l WHERE lower(l.language_code) = t.into_code LIMIT 1))
    FROM public.content_translation_table t WHERE t.translation_id = p_id;
$function$

