-- schema:   public
-- function: _topic_games_roll()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._topic_games_roll()
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  UPDATE public.topic_count_table k SET games = x.n
    FROM (SELECT c.topics_id, count(p.pools_id)::int AS n FROM public.topic_count_table c LEFT JOIN public.pools_table p ON p.topics_id = c.topics_id GROUP BY 1) x
   WHERE x.topics_id = k.topics_id AND x.n <> k.games;
$function$

