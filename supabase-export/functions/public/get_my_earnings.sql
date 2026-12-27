-- schema:   public
-- function: get_my_earnings(p_weeks integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_my_earnings(p_weeks integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_weeks int := greatest(4, least(coalesce(p_weeks, 12), 52));
  v_out jsonb;
BEGIN
  WITH src AS (
    SELECT 'questions'::text AS source, c.amount, c.created AS at, c.pools_id
      FROM public.contributor_earning_table c WHERE c.users_id = v_me
    UNION ALL
    SELECT 'prizes', m.pools_members_paid_amount, coalesce(nullif(p.pools_completed_at, '')::timestamptz, m.pools_members_created_at::timestamptz), m.pools_id
      FROM public.pools_members_table m JOIN public.pools_table p ON p.pools_id = m.pools_id
     WHERE m.users_id = v_me AND coalesce(m.pools_members_paid_amount, 0) > 0
    UNION ALL
    SELECT 'invites', e.amount, e.created, e.pools_id
      FROM public.invite_earning_table e WHERE e.inviter = v_me
  ),
  weeks AS (
    SELECT generate_series(date_trunc('week', now()) - (v_weeks - 1) * interval '1 week', date_trunc('week', now()), interval '1 week') AS wk
  )
  SELECT jsonb_build_object(
    -- _translate_01: parts of 'questions': what they translated, and what others translated of theirs.
    'translations', (SELECT round(coalesce(sum(translator_amount), 0), 2) FROM public.contributor_earning_table WHERE users_id = v_me),
    'translated_by_others', (SELECT round(coalesce(sum(writer_amount), 0), 2) FROM public.contributor_earning_table WHERE users_id = v_me),
    'writer_share', LEAST(public._translate_cfg('translate_writer_share', 20), 100),
    'total', (SELECT round(coalesce(sum(amount), 0), 2) FROM src),
    'month', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE at >= date_trunc('month', now())),
    'by_source', jsonb_build_object(
      'questions', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'questions'),
      'prizes',    (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'prizes'),
      'invites',   (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'invites')),
    'weekly', (SELECT jsonb_agg(jsonb_build_object(
                 'week', to_char(w.wk, 'YYYY-MM-DD'),
                 'questions', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'questions' AND at >= w.wk AND at < w.wk + interval '1 week'),
                 'prizes',    (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'prizes' AND at >= w.wk AND at < w.wk + interval '1 week'),
                 'invites',   (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'invites' AND at >= w.wk AND at < w.wk + interval '1 week'))
               ORDER BY w.wk) FROM weeks w),
    'latest', (SELECT coalesce(jsonb_agg(jsonb_build_object('source', source, 'amount', round(amount, 2), 'at', at, 'pools_id', pools_id) ORDER BY at DESC), '[]'::jsonb)
                 FROM (SELECT * FROM src ORDER BY at DESC LIMIT 10) l))
  INTO v_out;
  RETURN v_out;
END;
$function$

