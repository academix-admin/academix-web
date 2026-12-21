-- _results_04: the pool pipeline is the service's, not a client's (prepared 21 Dec 2026, NOT applied:
-- awaiting the owner's approval). grade/rank/reward/complete/pay/settle are executable by anon and
-- authenticated. Only record_pool (service_role) runs them; no web or app code calls them. Row
-- security limits the harm, but a client could push a pool through a step early.
-- Rollback: _results_04_pipeline_service_only.rollback.sql.
BEGIN;
REVOKE EXECUTE ON FUNCTION public.grade_pool_quiz(uuid)    FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rank_pool_quiz(uuid)     FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rank_pool_quiz()         FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.reward_pool_quiz(uuid)   FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.complete_pool_quiz(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.pay_pool_quiz(uuid)      FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.settle_pool_quiz(uuid)   FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.grade_pool_quiz(uuid), public.rank_pool_quiz(uuid), public.rank_pool_quiz(),
       public.reward_pool_quiz(uuid), public.complete_pool_quiz(uuid), public.pay_pool_quiz(uuid),
       public.settle_pool_quiz(uuid) TO service_role;
COMMIT;
