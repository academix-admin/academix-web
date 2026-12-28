-- _rwanda_02_no_withdraw: withdrawing is off in Rwanda too.
BEGIN;
UPDATE public.features_table f
   SET country_control = (SELECT jsonb_object_agg(l.key, CASE WHEN l.value ? 'rw' THEN jsonb_set(l.value, '{rw,value}', 'false') ELSE l.value END) FROM jsonb_each(f.country_control) l)
 WHERE f.features_checker IN ('Features.withdraw');
COMMIT;
