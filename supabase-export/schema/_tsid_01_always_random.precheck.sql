-- Expect one row, ready true.
SELECT md5(replace(prosrc, E'\r', '')) = '6a3699fb35a9c04197231db2cde0f741' AS ready FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'tsid';
