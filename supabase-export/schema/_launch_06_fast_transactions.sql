-- _launch_06: a person's transactions, found by their own payment profiles.
-- Before: "sender is mine OR receiver is mine" was asked across two joins, which no index can answer, so every
-- transaction on the platform was read (and its access rule run) for each caller: about 10 s on 25 Dec with 4,300 rows,
-- and slower with every player. Same rows, same order, same shape. Nothing else changes.
BEGIN;
CREATE OR REPLACE FUNCTION public.fetch_user_transactions(p_user_id uuid DEFAULT NULL::uuid, p_country text DEFAULT NULL::text, p_locale text DEFAULT NULL::text, p_gender text DEFAULT NULL::text, p_age text DEFAULT NULL::text, p_limit_by integer DEFAULT NULL::integer, p_after_transactions jsonb DEFAULT NULL::jsonb, p_search_key text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    sortID    TEXT;
    direction TEXT;
    mine      uuid[];
BEGIN

  -- [security] server-authoritative identity: ignore any client-supplied id when a JWT user exists, and
  -- rebind p_user_id to the authenticated user so the rest of the body is unchanged.
  -- Service-role callers (no auth.uid(), e.g. trusted Lambdas) keep the passed id.
  IF auth.uid() IS NOT NULL THEN
    p_user_id := auth.uid();
  END IF;

    sortID    := (p_after_transactions->>'sort_id')::TEXT;
    direction := (p_after_transactions->>'direction')::TEXT;
    -- The caller's own payment profiles first, so the two profile indexes find their transactions.
    mine := ARRAY(SELECT payment_profile_id FROM payment_profile_table WHERE users_id = p_user_id);
 
    RETURN QUERY
    WITH filtered_transactions AS (
        SELECT
            tt.transaction_id,
            tt.transaction_created_at,
            tt.transaction_sender_amount,
            tt.transaction_receiver_amount,
            tt.transaction_sender_rate,
            tt.transaction_receiver_rate,
            tt.transaction_fee,
            tt.transaction_type,
            tt.transaction_sender_status,
            tt.transaction_receiver_status,
            tt.transaction_sender_reference,
            tt.sort_created_id,
            tt.pools_id,
            tt.payment_profile_sender_id,
            tt.payment_profile_receiver_id
        FROM transaction_table tt
        WHERE
            (tt.payment_profile_sender_id = ANY (mine) OR tt.payment_profile_receiver_id = ANY (mine))
            AND (p_search_key IS NULL OR p_search_key = '' OR
                 tt.transaction_type ILIKE '%' || p_search_key || '%' OR
                 tt.transaction_sender_reference ILIKE '%' || p_search_key || '%' OR
                 tt.transaction_sender_amount::text ILIKE '%' || p_search_key || '%' OR
                 tt.transaction_receiver_amount::text ILIKE '%' || p_search_key || '%')
            -- Pagination filter applied HERE so LIMIT sees only valid cursor rows
            AND (sortID IS NULL OR (
                (direction = 'oldest' AND tt.sort_created_id::TEXT < sortID)
                OR
                (direction = 'latest' AND tt.sort_created_id::TEXT > sortID)
            ))
        ORDER BY
            CASE WHEN direction = 'oldest' OR direction IS NULL THEN tt.sort_created_id::TEXT ELSE NULL END DESC,
            CASE WHEN direction = 'latest'                      THEN tt.sort_created_id::TEXT ELSE NULL END ASC
        LIMIT p_limit_by
    )
    SELECT jsonb_build_object(
        'transaction_id',                ft.transaction_id,
        'transaction_created_at',        ft.transaction_created_at,
        'transaction_sender_amount',     ft.transaction_sender_amount,
        'transaction_receiver_amount',   ft.transaction_receiver_amount,
        'transaction_sender_rate',       ft.transaction_sender_rate,
        'transaction_receiver_rate',     ft.transaction_receiver_rate,
        'transaction_fee',               ft.transaction_fee,
        'transaction_type',              ft.transaction_type,
        'transaction_sender_status',     ft.transaction_sender_status,
        'transaction_receiver_status',   ft.transaction_receiver_status,
        'transaction_sender_reference',  ft.transaction_sender_reference,
        'payment_profile_sender_details', jsonb_build_object(
            'users_details', jsonb_build_object(
                'users_id',       surt.users_id,
                -- COALESCE: prefer user name, fall back to translated method identity (computed once)
                'users_names',    COALESCE(surt.users_names, (SELECT translation FROM translate(spmt.payment_method_identity, p_locale))),
                'payment_details', (to_jsonb(spdt) - 'payment_details_id')
            ),
            'payment_wallet_details', jsonb_build_object(
                'payment_wallet_id',       spwt.payment_wallet_id,
                'payment_wallet_currency', spwt.payment_wallet_currency,
                'payment_wallet_identity', spwt.payment_wallet_identity
            ),
            'payment_method_details', jsonb_build_object(
                'payment_method_id',      spmt.payment_method_id,
                'payment_method_checker', spmt.payment_method_checker,
                -- Single translate() call — not duplicated
                'payment_method_identity', (SELECT translation FROM translate(spmt.payment_method_identity, p_locale))
            )
        ),
        'payment_profile_receiver_details', jsonb_build_object(
            'users_details', jsonb_build_object(
                'users_id',       rurt.users_id,
                'users_names',    COALESCE(rurt.users_names, (SELECT translation FROM translate(rpmt.payment_method_identity, p_locale))),
                'payment_details', (to_jsonb(rpdt) - 'payment_details_id')
            ),
            'payment_wallet_details', jsonb_build_object(
                'payment_wallet_id',       rpwt.payment_wallet_id,
                'payment_wallet_currency', rpwt.payment_wallet_currency,
                'payment_wallet_identity', rpwt.payment_wallet_identity
            ),
            'payment_method_details', jsonb_build_object(
                'payment_method_id',      rpmt.payment_method_id,
                'payment_method_checker', rpmt.payment_method_checker,
                'payment_method_identity', (SELECT translation FROM translate(rpmt.payment_method_identity, p_locale))
            )
        ),
        'sort_created_id', ft.sort_created_id,
        'pools_id',        ft.pools_id
    )
    FROM filtered_transactions ft
    -- Single join to payment_profile_table per side (not duplicated from CTE)
    JOIN  payment_profile_table  sppt ON sppt.payment_profile_id = ft.payment_profile_sender_id
    LEFT JOIN users_table        surt ON surt.users_id            = sppt.users_id
    LEFT JOIN payment_method_table spmt ON spmt.payment_method_id = sppt.payment_method_id
    LEFT JOIN payment_wallet_table spwt ON spwt.payment_wallet_id = spmt.payment_wallet_id
    LEFT JOIN payment_details_table spdt ON spdt.payment_details_id = sppt.payment_details_id
 
    JOIN  payment_profile_table  rppt ON rppt.payment_profile_id = ft.payment_profile_receiver_id
    LEFT JOIN users_table        rurt ON rurt.users_id            = rppt.users_id
    LEFT JOIN payment_method_table rpmt ON rpmt.payment_method_id = rppt.payment_method_id
    LEFT JOIN payment_wallet_table rpwt ON rpwt.payment_wallet_id = rpmt.payment_wallet_id
    LEFT JOIN payment_details_table rpdt ON rpdt.payment_details_id = rppt.payment_details_id
 
    ORDER BY
        CASE WHEN direction = 'oldest' OR direction IS NULL THEN ft.sort_created_id::TEXT ELSE NULL END DESC,
        CASE WHEN direction = 'latest'                      THEN ft.sort_created_id::TEXT ELSE NULL END ASC;
END;
$function$;
COMMIT;
