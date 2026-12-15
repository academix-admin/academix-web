-- schema:   public
-- function: fetch_user_activation_status(p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.fetch_user_activation_status(p_user_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_result  BOOLEAN;
    -- Trusted: a request carrying a service_role JWT (the content Lambdas' assert_can_contribute
    -- path, which passes an already-verified id), or a direct database session with NO JWT claims
    -- as an admin role (SQL editor, migrations). PostgREST sets request.jwt.claims on every request,
    -- anon included, so a client never matches the second branch. Stricter than the previous
    -- session_user-only check, as in the 2026-10-17 remediation (update_user_payment).
    v_trusted BOOLEAN := coalesce(auth.jwt()->>'role', '') = 'service_role'
                         OR (coalesce(current_setting('request.jwt.claims', true), '') = ''
                             AND session_user IN ('postgres', 'supabase_admin'));
BEGIN
    -- Browser callers may never name a user: p_user_id is overwritten with auth.uid().
    IF NOT v_trusted THEN
        p_user_id := auth.uid();
    END IF;

    SELECT
        -- Earned roles (ACADEMIX_PLAN Part VIII 3): the current role was granted (earned,
        -- verified or invited). role_grants is append-only, so this cannot be forged by an update.
        EXISTS (
            SELECT 1 FROM role_grants g
             WHERE g.users_id = ut.users_id AND g.roles_id_to = ut.roles_id
        )
        OR (
            -- Unchanged: active flag plus student, or a confirmed legacy buy-in.
            ut.users_active = TRUE
            AND
            (
                rt.roles_checker = 'Roles.student'
                OR (
                    rt.roles_checker <> 'Roles.student'
                    AND (tt.transaction_receiver_amount + 1) >= rt.roles_buy_in
                    AND tt.transaction_sender_status   = 'TransactionStatus.success'
                    AND tt.transaction_receiver_status = 'TransactionStatus.success'
                )
            )
        )

    INTO v_result
    FROM        users_table       ut
    LEFT JOIN   roles_table       rt ON rt.roles_id      = ut.roles_id
    LEFT JOIN   transaction_table tt ON tt.transaction_id = ut.transaction_id
                                    AND tt.transaction_type = 'TransactionType.buy_in'
    WHERE ut.users_id = p_user_id;

    RETURN COALESCE(v_result, FALSE);

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'fetch_user_activation_status error for user %: %', p_user_id, SQLERRM;
        RETURN FALSE;
END;
$function$;
