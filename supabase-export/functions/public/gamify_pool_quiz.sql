-- schema:   public
-- function: gamify_pool_quiz(p_pool_id uuid, jwt_token text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.gamify_pool_quiz(p_pool_id uuid, jwt_token text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results JSONB[]; 
  result JSONB;
  member UUID;
  member_id UUID;
  member_rank INT;
  member_category TEXT;
  pool_data RECORD;
BEGIN

    SELECT * INTO pool_data FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;
    
    IF NOT FOUND OR pool_data.pools_paid_at IS NULL OR pool_data.pools_gamified_at IS NOT NULL THEN 
      RETURN;
    END IF;
     
    -- Get all members 
    SELECT array_agg(
      jsonb_build_object(
        'users_id', pmt.users_id,
        'member_id',pmt.pools_members_id,
        'rank', pmt.pools_members_rank,
        'category',pmt.pools_members_category
      )                    
    ) INTO results
    FROM pools_members_table pmt
    WHERE pmt.pools_id = p_pool_id;

    -- _results_02: a pool with no members is just marked (array_length of an empty array is NULL).
    FOR i IN 1..COALESCE(array_length(results, 1), 0) LOOP
      result := results[i];
      member_id := (result->>'member_id')::UUID;
      member := (result->>'users_id')::UUID;
      member_rank := (result->>'rank')::INT;  
      member_category := (result->>'category')::TEXT;


      -- _results_02: missions and achievements in this transaction (they were fire-and-forget
      -- async_rpc calls, and the pool was marked gamified whether or not they landed). Progress is
      -- no longer sent: get_user_engagement reads the quiz records (_results_01).
      PERFORM public.apply_mission_progress(
            member,
            jsonb_build_object('types', to_jsonb(array['MissionType.first_quiz']))
      );
      PERFORM public.apply_achievements_progress(
            member,
            jsonb_build_object(
              'types', to_jsonb(array['AchievementType.first_top']),
              'rank_category', member_category
            )
      );

      -- _rewards_01: a new level pays play credit (level x 50, valid 7 days). Its own block, so a
      -- credit that fails never stops this game's other rewards; the next game catches it up.
      BEGIN
        PERFORM public.apply_level_credit(member);
      EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'gamify_pool_quiz: level credit for % failed: %', member, SQLERRM;
      END;

    END LOOP;

    -- _invite_01: the inviters' share of this pool's charge and the first-paid-quiz credits, in this
    -- transaction (idempotent per pool and friend).
    PERFORM public.apply_invite_progress(p_pool_id);

    -- Mark pool as gamified
    UPDATE pools_table 
    SET pools_gamified_at = clock_timestamp()
    WHERE pools_id = pool_data.pools_id;

    RETURN;
END;
$function$

