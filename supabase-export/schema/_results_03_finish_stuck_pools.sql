-- _results_03: finish the pools stuck before completion (after _results_01 is applied).
-- RECOMMENDED, but it pays: complete_pool_quiz pays each member the prize the reward step already
-- set (coins, through handle_user_payment), skips anyone already paid, and marks the pool complete.
-- Run step 1, read the list, then step 2. Step 2 is one transaction: any error, nothing changes.

-- Step 1 (read-only): the stuck pools, how many members are owed and how much.
SELECT p.pools_id, p.pools_rewarded_at,
       count(m.*) FILTER (WHERE m.pools_members_paid_amount IS NULL) AS members_unpaid,
       COALESCE(sum(m.pools_members_price) FILTER (WHERE m.pools_members_paid_amount IS NULL), 0) AS coins_owed
FROM pools_table p JOIN pools_members_table m ON m.pools_id = p.pools_id
WHERE p.pools_rewarded_at IS NOT NULL AND p.pools_completed_at IS NULL
GROUP BY p.pools_id, p.pools_rewarded_at
ORDER BY p.pools_rewarded_at;

-- Step 2: complete them (the pay and gamify steps then run as usual on their schedule).
BEGIN;
SELECT public.complete_pool_quiz(p.pools_id)
FROM pools_table p
WHERE p.pools_rewarded_at IS NOT NULL AND p.pools_completed_at IS NULL;
-- Check: this should now be 0, or only pools whose members have no wallet profile.
SELECT count(*) AS still_stuck FROM pools_table WHERE pools_rewarded_at IS NOT NULL AND pools_completed_at IS NULL;
COMMIT;
