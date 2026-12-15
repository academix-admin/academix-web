# Creator counts: read the creator from the map

**Status: applied to live on 15 Dec 2026.** After 02: `04_db_tests.sql` passes 18 of 18 (11 INFO
lines, creators who can't see the record), and `../2026-12-15-route-by-id/04_db_tests.sql` passes
25 of 25. Mirrors in `supabase-export/functions/public/` regenerated from live.

Plan: `ACADEMIX_PLAN.md` Part IV §6.1. It follows the route-by-id package (`../2026-12-15-route-by-id/`).

## The bug

The creator library's cards show "N quizzes, N questions" on web and app. The numbers come from:
- `fetch_categories`: `user_created_topic` and `user_created_question`;
- `fetch_topics`: `user_created_question`.

The old direct query in the app (commented out in `lib/supabase/extention.dart`) shows they mean
**what you created in it**, next to separate totals (`generalCreated…`).

The functions compare `users_creator_id = <caller>`, but `topics_table` and `questions_table` have
no such column. The creator is the `*_created_by` **map**, `{"en": users_id, "fr": users_id}`, one
creator per language version. So Postgres binds `users_creator_id` to the list's own CTE column,
the record's creator, and each count reads:
- **if you own the category or topic:** everything in it, whoever made it;
- **otherwise:** 0, even for what you made.

On live, 15 Dec 2026:
- 11 topics in 10 categories, and 13 questions, were made by someone other than the category's
  owner;
- `04_db_tests.sql` run against today's functions: **11 failures in 29 checks**. Example: the
  "3d Printing" category shows 4 quizzes and 9 questions to its owner, who made 3 and 3.

Questions also carry their own `topic_category_id`. Six from April 2025 disagree with their
topic's category. Today's `submit_question_content` takes the category from the topic, so only
those six are affected.

## The fix (02_migration.sql)

- **What it counts:** what the caller made in the category or topic. The creator is read from the
  map in the record's language, `translate(<map>, v_locale)`, exactly as these functions already
  read the record's own creator.
- **Questions are counted through their topic**, whose category is authoritative. The six
  mis-filed questions count correctly without editing any content.
- **Same change in four functions:** `fetch_categories`, `fetch_topics`, `get_category_by_id` and
  `get_topic_by_id`. The by-id rows stay identical to the list rows.
- **search_path:** the by-id functions also get the lists' `public, extensions, personal`.
- **Nothing else changes.** The diff against `original/` is the count lines only, plus that
  search_path and a comment on the by-id functions.
- **Safety:** one transaction. It refuses to run unless all four functions are exactly the reviewed
  versions (body md5s). Afterwards it checks the new md5s, the grants and the search_path.
- **Clients:** no change. Same fields, now right.

## Proven so far

`node dryrun.mjs` (PGlite) loads the four functions exactly as they are live, the real visibility
checks, and data where someone else made a topic and questions inside a category.
- **Before 02:** the counts are wrong in the way live shows (the owner is credited with the other
  person's work; that person gets 0).
- **After 02:** right from both sides, the mis-filed question included. `general_questions` is
  unchanged.
- **Identical rows:** each by-id row still equals its list row, from both sides.
- **Re-runs:** 02 refuses to run twice; 03 restores the exact originals, search_path included, and
  refuses to run twice; 02 applies again.

`04_db_tests.sql` on live, read-only and rolled back, run against today's functions: 11 of 29
fail, as expected. It is the check to run after 02.

## Applying it (about 5 minutes, SQL editor)

1. Run `02_migration.sql`. It checks itself before and after.
2. Run `04_db_tests.sql`. Expect `ALL n PASSED`.
   - INFO lines are creators who can't see that record; visibility is unchanged by design.
3. Run `../2026-12-15-route-by-id/04_db_tests.sql`. Expect all passed: the lists and by-id
   functions still match.
4. If anything is wrong, run `03_rollback.sql`.
5. Regenerate the four mirrors in `supabase-export/functions/public/` from live.

## Also found: four dead functions on live

`get_all_topic_questions`, `get_user_topic_questions`, `get_creator_quizzes` and
`topic_category_creator` are written against the old schema: `qt.users_creator_id`,
`approval_table`, `*_control_table`, `translation_table`.
- No client calls them (academix-web, academix-app, academix-management), and no database function
  does either.
- They would fail if called.
- They are candidates for a quarantine migration: save the definitions to `_unused/`, then drop
  them. That is a separate decision.
