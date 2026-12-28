-- One row. on_now: the switches as they are. in_a_game: people with an entry in a game not finished (0 is best: a game under way still finishes, and its entries come back if it cannot).
SELECT (SELECT jsonb_object_agg(features_checker, features_active) FROM features_table WHERE features_checker IN ('Features.quiz_taking', 'Features.top_up', 'Features.buy_in', 'Features.withdraw')) AS on_now,
  (SELECT count(*) FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE p.pools_status <> 'Pools.closed') AS in_a_game;
