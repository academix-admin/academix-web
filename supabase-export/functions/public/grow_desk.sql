-- schema:   public
-- function: grow_desk()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.grow_desk()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _may('numbers') THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Grow.ok',
    'plays', (SELECT jsonb_agg(jsonb_build_object('play', p.play, 'mode', p.mode, 'note', p.note, 'result', _grow_result(p.play),
        'waiting', (SELECT jsonb_build_object('run', r.run_id, 'people', r.people, 'held', r.held, 'at', r.made_at) FROM grow_run_table r WHERE r.play = p.play AND r.state = 'waiting'),
        'last', (SELECT jsonb_build_object('people', r.people, 'at', r.decided_at, 'by_itself', r.by_itself) FROM grow_run_table r WHERE r.play = p.play AND r.state = 'sent' ORDER BY r.decided_at DESC LIMIT 1)) ORDER BY p.play) FROM grow_play_table p),
    'links', coalesce((SELECT jsonb_agg(jsonb_build_object('slug', l.slug, 'name', l.name, 'goes', l.goes, 'at', l.made_at,
        'opens', coalesce((SELECT sum(o.opens) FROM grow_open_table o WHERE o.slug = l.slug), 0), 'people', c.people, 'accounts', c.accounts, 'played', c.played, 'back', c.back) ORDER BY l.made_at DESC)
      FROM (SELECT * FROM grow_link_table WHERE ended_at IS NULL ORDER BY made_at DESC LIMIT 50) l,
        LATERAL (SELECT count(*) AS people, count(*) FILTER (WHERE NOT f.guest) AS accounts, count(*) FILTER (WHERE _grow_active(f.users_id, f.came_at - interval '1 day', now())) AS played,
          count(*) FILTER (WHERE _grow_active(f.users_id, f.came_at + interval '20 hours', now())) AS back FROM grow_from_table f WHERE f.slug = l.slug) c), '[]'),
    'said', coalesce((SELECT jsonb_object_agg(kind, n) FROM (SELECT kind, count(*) AS n FROM tell_us_table WHERE created_at > now() - interval '7 days' GROUP BY kind) k), '{}'));
END $function$

