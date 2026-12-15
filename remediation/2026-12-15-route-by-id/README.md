# Route by id: the server change

**Status: APPLIED to production on 2026-12-15**, at the owner's request ("You apply it now").
- `01_precheck.sql` matched on every point:
  - the three list md5s;
  - every helper present, and no name clash;
  - at most 1 settings row per record.
  - It also confirmed that `topics_table`, `questions_table` and `topic_category_table` have no
    `users_creator_id` column.
- `04_db_tests.sql` on live: **ALL 25 PASSED, 0 skipped**, rolled back (the report is raised as an
  error, so nothing is kept):
  - access and unknown ids;
  - 4 categories and 6 topics identical to their owner's list rows;
  - 8 member checks of a quiz identical to the explore row.
- **Not exercised on live:**
  - "hidden from an outsider": every member found has view permission on those owners' content
    through `users_roles_access`, so the lists show it to them too;
  - "the active quiz": every pool on live is `Pools.closed`.
  - Both are proven in `dryrun_data.mjs`.
- The tests send each member's registered country as `cf-ipcountry`, which is the header
  `gate_check` reads for signed-in callers in production. Without it the country control hides
  every quiz.
- The `supabase-export` mirrors are regenerated from live.

Plan: `ACADEMIX_PLAN.md` Part IV §6.1.

The Flutter app's routes now carry an id, not the record. When the handed-over record is missing (a
deep link, a notification tap, or the app restored after the system killed it), the screen reads the
record from the database by id. Three routes had no such read. This package adds them:

| Function | Returns | Same check and row as |
|---|---|---|
| `get_category_by_id(p_locale, p_category_id)` | one category, or NULL | `fetch_categories` |
| `get_topic_by_id(p_locale, p_topic_id)` | one topic, or NULL | `fetch_topics` |
| `get_quiz_topic_by_id(p_locale, p_topic_id)` | one quiz, or NULL | `fetch_available_quizzes`, and `get_active_quiz` for the caller's live pool |

**The rule: an id can never open something its list would hide.**
- Each function runs the same visibility check as its list, with the same arguments and the same
  locale handling.
- Each returns the same row, so the clients parse it with the parser they already use for the list.
- Only the filters that decide where a record is listed (which tab, which page) are left out.
  They don't decide whether the caller may see it.
- Identity comes from the JWT through `gate_check`. No user id is taken from the client.
- Signed-in callers only: anon has no EXECUTE.
- All three are `SECURITY INVOKER`, like the lists.

It is additive: three new functions, nothing replaced. The rollback drops them, and clients then
fall back to the list the record came from, which is what they do today.

## Found while writing this

The lists' counts don't mean what their names say. `fetch_categories` returns `user_created_topic`
and `user_created_question`, and `fetch_topics` returns `user_created_question`. They count
`... WHERE users_creator_id = <caller>`.

But neither `topics_table` nor `questions_table` has a `users_creator_id` column (see
`supabase-export/schema/public.sql`). So Postgres binds the name to the list's own CTE column, the
**record's** creator. Each count is therefore everything in the category or topic when the caller
owns it, and 0 otherwise.

The new functions write that same meaning out explicitly (`who.creator_id = v_user_id`), so their
rows are identical to the lists'. Fixing the meaning is a separate change to the lists and to these
functions together. It needs a decision on what the creator library should show.

## Proven so far (no live access)

1. `node dryrun.mjs` runs on stand-in helpers with the real signatures. Result: 02 applies and its
   post-assertions pass; 02 a second time is refused; 03 removes the functions; 03 a second time is
   refused; 02 applies again.
2. `node dryrun_data.mjs` loads the **real** list functions and visibility checks, exactly as
   mirrored: `fetch_categories`, `fetch_topics`, `fetch_available_quizzes`, `get_active_quiz`,
   `fetch_general_content_check`, `get_quiz_content_check`, `permission_checker` and
   `get_approval_checker`. It runs them on a small data set, then 02, then the real
   `04_db_tests.sql`. Result: **ALL 20 PASSED, 0 skipped**, plus 7 more cases:
   - the assigned reviewer can open a category; an unrelated student can't open it or its topic;
   - the live-pool member can open their active quiz, and it equals `get_active_quiz`;
   - an outsider can open a public quiz, but not once it is hidden.

Both runs use the PGlite install in `../2026-12-15-earned-roles/dryrun/node_modules`.

**What the stand-in can't prove:** the real `gate_check` (it also gates by region), and the real
`translate`, `decontrol`, `build_control` and `get_pool_details`. The stand-ins are simplified, but
the lists and the new functions use them identically. `04_db_tests.sql` on live covers this.

## Applying it (about 5 minutes, SQL editor)

1. **Precheck.** Run `01_precheck.sql` and keep the output.
   - Section 1 must show the three md5s in its notes. A different md5 means a list changed after
     these functions were written; stop and send it for review.
   - Section 3 should show at most 1 settings row per category and per topic.
2. **Migrate.** Run `02_migration.sql`. It is one transaction.
3. **Test.** Run `04_db_tests.sql`. It only reads, and it rolls back. Expect `ALL n PASSED`.
   - A SKIP means there was no suitable live data for that group; it is not a failure.
   - Send the output either way.
4. **Mirror.** Tell me it's applied. I'll regenerate the `supabase-export` mirrors from live.
5. **If anything is wrong:** run `03_rollback.sql`.

## The clients

- **App:** done on branch `earned-roles-and-id-routes`. The routes' `fetch` calls these three
  functions: creator category and topic in the creator library routes, and the quiz in the two
  commitment routes.
  - Until 02 is applied, those calls fail and the screen goes back to its list. That is the
    behaviour today, so the app can ship before the migration.
- **Web:** the creator library screens that would use the first two are not built on web yet
  (Part VIII §9.1). The web's quiz commitment is keyed by pool id and still pops to the stack
  root when `useObject` has nothing. Moving it to `get_quiz_topic_by_id` is the web half of this.
