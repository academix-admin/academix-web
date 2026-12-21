-- _results_04 ROLLBACK: the grants as they were (anon and authenticated could execute).
BEGIN;
GRANT EXECUTE ON FUNCTION public.grade_pool_quiz(uuid), public.rank_pool_quiz(uuid), public.rank_pool_quiz(),
      public.reward_pool_quiz(uuid), public.complete_pool_quiz(uuid), public.pay_pool_quiz(uuid),
      public.settle_pool_quiz(uuid) TO PUBLIC, anon, authenticated;
COMMIT;
