-- One row, true: the new functions are there.
SELECT to_regprocedure('public.sign_in_contact(text,text,text)') IS NOT NULL AS new_ones_there;
