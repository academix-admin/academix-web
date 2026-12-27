-- schema:   public
-- function: _translation_source(p_kind text, p_id uuid, p_from text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translation_source(p_kind text, p_id uuid, p_from text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE p_kind
    WHEN 'question' THEN (SELECT jsonb_build_object('text', q.questions_identity ->> p_from, 'why', nullif(btrim(coalesce(q.questions_explanation ->> p_from, '')), ''), 'image', q.questions_image,
        'in', (SELECT coalesce(t.topics_identity ->> p_from, t.topics_identity ->> 'en') FROM public.topics_table t WHERE t.topics_id = q.topics_id),
        'options', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', o.options_id, 'text', coalesce(o.options_identity ->> p_from, o.options_identity ->> 'en', '')) ORDER BY o.options_created_at, o.options_id), '[]'::jsonb)
                      FROM public.options_table o WHERE o.questions_id = q.questions_id
                       AND coalesce(o.options_identity ->> p_from, o.options_identity ->> 'en', '') ~ '[[:alpha:]]'))   -- a number is the same in every language
      FROM public.questions_table q WHERE q.questions_id = p_id)
    WHEN 'topic' THEN (SELECT jsonb_build_object('text', t.topics_identity ->> p_from, 'image', t.topics_image, 'options', '[]'::jsonb,
        'in', (SELECT coalesce(c.topic_category_identity ->> p_from, c.topic_category_identity ->> 'en') FROM public.topic_category_table c WHERE c.topic_category_id = t.topic_category_id))
      FROM public.topics_table t WHERE t.topics_id = p_id)
    ELSE (SELECT jsonb_build_object('text', c.topic_category_identity ->> p_from, 'image', c.topic_category_image, 'options', '[]'::jsonb) FROM public.topic_category_table c WHERE c.topic_category_id = p_id)
  END;
$function$

