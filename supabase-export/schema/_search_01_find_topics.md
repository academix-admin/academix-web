# _search_01: find a topic or a question by name

`fetch_topics` and `fetch_questions` take `p_search_key`; `practice_public_topics` takes `p_search_key`, `p_skip` and `p_limit_by` (30, never more than 50) and says `more`.
Every new argument has a default: the website and apps that are live now keep working before, during and after. No table and no data is touched.

1. `_search_01_find_topics.precheck.sql`: three rows, `as_expected` true in each.
2. `_search_01_find_topics.sql`, as one run.
3. Refresh the mirror (`node export-supabase.mjs`), then push the website and app that use it: before step 2 their search answers "could not load".

Back: `_search_01_find_topics.rollback.sql` (push the older website first). Tested on a copy: `node dryrun/run.mjs _search_01_find_topics`.
