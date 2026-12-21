-- _invite_01 PRECHECK: read-only. Every row must match.
WITH expected(sig, md5_a, md5_b) AS (VALUES
  ('gamify_pool_quiz(uuid,text)', '1768a776d25d8f467ad481dd9d66cf20', 'eec1fcaf7f02cd22306ad72c313a17ea'),
  ('handle_referral_payment(uuid,numeric,text,text)', 'eddf14d464668d69b6b993c9e79b460b', 'b2f8324637f7ecedf1926f8a99bbcce6'),
  ('friends_list(text,timestamptz,uuid,text,integer)', 'd3feb5e58a34505d75bb58703ddf09a2', '55e0d014f98f3904fc1b8fb1d236332d'),
  ('_friend_row(uuid,uuid,text,uuid,timestamptz,text)', '67914e9bc265bc613371a1d665ce5a8f', 'd51ad57a9d3d2ddd36f954ae875e2007')
)
SELECT e.sig, md5(pg_get_functiondef(p.oid)) IN (e.md5_a, e.md5_b) AS matches
FROM expected e JOIN pg_proc p ON p.oid = to_regprocedure('public.' || e.sig);
