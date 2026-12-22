SELECT to_regprocedure('public.practice_available(text,uuid)') IS NULL AS not_yet, to_regprocedure('public._practice_eligible(uuid,uuid,text)') IS NOT NULL AS has_eligible;
