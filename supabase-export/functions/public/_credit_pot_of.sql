-- schema:   public
-- function: _credit_pot_of(p_source text, p_description text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_pot_of(p_source text, p_description text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT CASE upper(coalesce(p_source, ''))
    WHEN 'STREAK' THEN 'streak' WHEN 'MISSION' THEN 'mission' WHEN 'ACHIEVEMENT' THEN 'achievement'
    WHEN 'LEVEL' THEN 'level' WHEN 'REFERRAL' THEN 'invite' WHEN 'REPORT' THEN 'report'
    WHEN 'ADVERT' THEN 'advert' WHEN 'HUNT' THEN 'hunt' WHEN 'LABEL' THEN 'labelling' ELSE 'promo' END
$function$;
