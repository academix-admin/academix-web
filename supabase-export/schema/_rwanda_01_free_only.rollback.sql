-- The two on again in Rwanda: only after a lawyer there says yes.
BEGIN;
UPDATE public.features_table f
   SET country_control = (SELECT jsonb_object_agg(l.key, CASE WHEN l.value ? 'rw' THEN jsonb_set(l.value, '{rw,value}', 'true') ELSE l.value END) FROM jsonb_each(f.country_control) l)
 WHERE f.features_checker IN ('Features.quiz_taking', 'Features.top_up');
COMMIT;
