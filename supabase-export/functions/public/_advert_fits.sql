-- schema:   public
-- function: _advert_fits(c advert_campaign_table, p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._advert_fits(c advert_campaign_table, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_age int; v_country uuid; v_lang uuid;
BEGIN
  IF c.owner_id = p_user THEN RETURN false; END IF;                     -- nobody is paid for their own advert
  IF c.min_age > 0 OR c.max_age IS NOT NULL THEN
    v_age := public._user_age(p_user);
    IF v_age IS NULL OR v_age < c.min_age OR (c.max_age IS NOT NULL AND v_age > c.max_age) THEN RETURN false; END IF;
  END IF;
  IF c.countries IS NOT NULL OR c.languages IS NOT NULL THEN
    SELECT country_id, language_id INTO v_country, v_lang FROM users_table WHERE users_id = p_user;
    IF c.countries IS NOT NULL AND (v_country IS NULL OR NOT v_country = ANY (c.countries)) THEN RETURN false; END IF;
    IF c.languages IS NOT NULL AND (v_lang IS NULL OR NOT v_lang = ANY (c.languages)) THEN RETURN false; END IF;
  END IF;
  RETURN true;
END $function$

