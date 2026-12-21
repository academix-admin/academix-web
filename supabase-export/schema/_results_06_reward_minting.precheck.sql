-- _results_06 PRECHECK: read-only. Run before the migration.
-- 1. The live functions must match the mirror (any false: stop and refresh the mirror).
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('claim_user_streaks(text)', '8fd7b01fef82310d0c75166942b0294d', '1e7e8abc636bf16ddd29c5e9e85812e7'),
  ('claim_user_mission(text,uuid)', 'f5b7017cedb76524692d35f16385fe38', '738845b301982ce33f91496d6bf14607'),
  ('claim_user_achievements(text,uuid)', '54fb2312a80167ee71e0e09e5e167642', '8445a7afba49ac49daae4cac16c3cb26'),
  ('charge_user_quiz_pool(uuid,uuid,text,text,text,text,text)', '7cefe9e93c4b271c7fcb94b786b16be2', '087b6881fa31af8d6235e7adbc29c42d')
)
SELECT e.sig, md5(pg_get_functiondef(p.oid)) AS live_md5,
       md5(pg_get_functiondef(p.oid)) IN (e.md5_a, e.md5_b) AS matches
FROM expected e JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);
