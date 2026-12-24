-- schema:   public
-- function: get_user_balance(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_user_balance(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE 
    p_user_id uuid := auth.uid();
    result JSONB;
BEGIN


    -- Attempt to retrieve the user's balance information
    SELECT jsonb_build_object(
           'users_id', ubt.users_id,
           'users_balance_amount', ubt.users_balance_amount,
           'users_balance_updated_at', ubt.users_balance_updated_at,
           -- _treasury_02: prize money won with play credit, still locked for withdrawal
           'users_balance_locked', public._credit_locked(ubt.users_id),
           'users_balance_withdrawable', GREATEST(ubt.users_balance_amount - public._credit_locked(ubt.users_id), 0),
           'credit_unlock_ratio', public._credit_unlock_ratio()
    ) INTO result 
    FROM personal.users_balance_table ubt
    WHERE ubt.users_id = p_user_id;

    RETURN result;
    
END;
$function$;
