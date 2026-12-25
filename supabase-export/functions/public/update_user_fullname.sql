-- schema:   public
-- function: update_user_fullname(p_locale text, p_fullname text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.update_user_fullname(p_locale text, p_fullname text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "profile_value": null, "error": null}';
    updated_name TEXT;
BEGIN

    -- Validate required parameters
    IF p_user_id IS NULL OR p_fullname IS NULL OR p_fullname = '' THEN
        result := jsonb_set(result, '{status}', '"ProfileStatus.invalid_parameters"', false);
        RETURN result;
    END IF;

    -- _pay_04: with a withdrawal account saved, the name is locked (only a change of case or spacing passes),
    -- or anyone could rename to match someone else's account. Off with the withdraw_name_match switch.
    IF public._withdraw_name_rule_on()
       AND EXISTS (SELECT 1 FROM payment_profile_table ppt JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
                   WHERE ppt.users_id = p_user_id AND ppt.payment_profile_sell_active AND pm.payment_method_checker = 'PaymentMethod.bank_transfer')
       AND public._name_words(p_fullname) IS DISTINCT FROM public._name_words((SELECT users_names FROM users_table WHERE users_id = p_user_id)) THEN
        result := jsonb_set(result, '{status}', '"ProfileStatus.name_locked"', false);
        RETURN result;
    END IF;

    -- Update the full name
    UPDATE users_table 
    SET users_names = p_fullname 
    WHERE users_id = p_user_id
    RETURNING users_names INTO updated_name;

    -- Check if any row was actually updated
    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"ProfileStatus.user_not_found"', false);
        RETURN result;
    END IF;

    result := jsonb_set(result, '{status}', '"ProfileStatus.success"', false);
    result := jsonb_set(result, '{profile_value}', to_jsonb(updated_name), false);
    
    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"ProfileStatus.error"', false);
        RETURN result;
END;
$function$

