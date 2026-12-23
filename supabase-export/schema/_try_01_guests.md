# _try_01: use it before signing up; 3 days to keep it (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "What they made"). Prechecks matched (md5 of share_create_quiz,
> share_group_create, share_claim; no cleanup function or job; `auth.users.is_anonymous` present; every quiz
> owner has an auth account). Dry run `DRYRUN_OK guest=group+3quizzes(4th refused) claim={made 3, groups 1}
> cleanup={groups 1, quizzes 1}`. Post-check: pg_cron `guest-cleanup` at 03:15 daily; the cleanup has no
> grants; the quiz owner key now points to `auth.users`. Live: a fresh browser at `/try/group` made a group
> and a 5-question quiz with no account; the claim ticket was kept on the device.

Owner, 23 Dec 2026: "share a teacher the group features, clicks, uses straight away... record is like the
anonymous and after 3 days if user wasn't convinced to sign up, we delete the record".

- A guest (Supabase anonymous sign-in, as for playing a shared quiz) can make quizzes (3 a day) and groups (3
  open). `share_quiz_table.share_quiz_owner` now references `auth.users(id)` (accounts and guests), not only
  profiles.
- `share_claim` (the device's claim ticket, handed in by ShareClaim once an account signs in) also moves the
  guest's quizzes, groups and memberships to the account; it returns `made` and `groups`.
- `_guest_cleanup()` (daily): quizzes and groups made by guests more than 3 days ago who never signed up are
  deleted, with their questions, options, plays, answers, comments and members. **Plays a guest made on other
  people's quizzes stay** (owner's choice). Reward quizzes are never deleted (guests cannot fund one).
- Web: public `/try/group` (name a group, write a quiz in plain cards, share the link, the leaderboard; a banner
  with the 3 days and Sign up); signed-in Groups has "Share with a teacher or leader" (copies `/try/group`).

Rollback: `_try_01_guests.rollback.sql` restores the three functions and removes the job and cleanup. Restoring
the profile-only owner key works only after no guest owns a quiz.
