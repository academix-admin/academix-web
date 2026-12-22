-- _quiz_02 PRECHECK: read-only. Run AFTER _quiz_01 is applied (update_pool_status is expected
-- as _quiz_01 leaves it).
-- 1. The live functions must match (any false: stop, send back pg_get_functiondef).
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('update_user_balance()', '26381d81e9ffbc935f4ee9f5ad063e88', 'f8a12a346539d96b0c3e09fd3b64144f'),
  ('charge_user_quiz_pool(uuid,uuid,text,text,text,text,text)', '84b067500111ac8eaf90d411e8cb67b6', '7bd6e96d453abeae874119384e34e600'),
  ('complete_pool_users_charge(uuid)', '575aad614b3f93e4a30b240594fe2354', '2dc159237cc8def3a3afc9bd79e4fa5e'),
  ('update_pool_status(uuid,text,boolean)', '43e0e7b317aa4f4162db14b121074ebb', '7a2eb5b5462bc5064a2ed3723f69544d')
)
SELECT e.sig, md5(replace(pg_get_functiondef(p.oid), chr(13), '')) AS live_md5,
       md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN (e.md5_a, e.md5_b) AS matches
FROM expected e JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);

-- 2. Change codes issued at join whose entry was never taken (the join-and-leave hole). For the record;
--    a code here may already be spent. Codes made by charge_user_quiz_pool carry the entry's pool.
SELECT count(*) AS change_codes, COALESCE(sum(rct.redeem_code_amount), 0) AS value
FROM redeem_code_table rct
WHERE rct.pools_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = rct.pools_id AND m.users_id = rct.users_id);

-- 3. Is anything else a BEFORE DELETE trigger on transaction_table already?
SELECT tgname FROM pg_trigger WHERE tgrelid = 'public.transaction_table'::regclass AND NOT tgisinternal;
