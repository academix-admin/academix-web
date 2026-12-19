-- Rollback for _identity_checks_scale.sql (applied 2026-12-19). Restores the three functions exactly as
-- they were (from the mirror taken before the change) and removes the new indexes. One statement at a
-- time; recreate idx_users_table_id only if something proves it is needed (it duplicates the pkey).
DROP INDEX CONCURRENTLY IF EXISTS public.users_table_users_email_idx;
DROP INDEX CONCURRENTLY IF EXISTS public.users_table_users_phone_idx;
DROP INDEX CONCURRENTLY IF EXISTS public.users_table_username_lower_key;
-- CREATE INDEX CONCURRENTLY idx_users_table_id ON public.users_table USING btree (users_id);
CREATE OR REPLACE FUNCTION public.check_username_exist(p_username text)
 RETURNS boolean
 LANGUAGE plpgsql
AS $function$
DECLARE
    result INTEGER;
    formatted_username TEXT;
BEGIN
    -- Add @ if it doesn't exist at the start
    IF LEFT(p_username, 1) <> '@' THEN
        formatted_username := CONCAT('@', p_username);
    ELSE
        formatted_username := p_username;
    END IF;
    
    -- Check if the formatted username exists
    SELECT 1 INTO result 
    FROM users_table 
    WHERE users_username = formatted_username;
    
    RETURN FOUND;
EXCEPTION
    WHEN OTHERS THEN
        RETURN FALSE;
END;
$function$

;
CREATE OR REPLACE FUNCTION public.check_email_exist(p_email text)
 RETURNS boolean
 LANGUAGE plpgsql
AS $function$
DECLARE
    result INTEGER;
BEGIN
    SELECT 1 INTO result FROM users_table WHERE users_email = p_email AND users_login_type = 'UserLoginType.email';
    
    IF FOUND THEN
        RETURN TRUE;
    ELSE
        RETURN FALSE;
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RETURN FALSE;
END;
$function$

;
CREATE OR REPLACE FUNCTION public.check_phone_exist(p_phone text)
 RETURNS boolean
 LANGUAGE plpgsql
AS $function$
DECLARE
    result INTEGER;
BEGIN
    SELECT 1 INTO result FROM users_table WHERE users_phone = p_phone AND users_login_type = 'UserLoginType.phone';
    
    IF FOUND THEN
        RETURN TRUE;
    ELSE
        RETURN FALSE;
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RETURN FALSE;
END;
$function$

;
