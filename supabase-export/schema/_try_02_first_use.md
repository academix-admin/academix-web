# _try_02: one of each to try, then sign up (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "after the first use of the feature a second use is sign up"). Prechecks
> matched; dry run `DRYRUN_OK first group and quiz free, second of each asks to sign up`.
> **_try_02b applied** (owner: "i permit"): a guest also lists and closes their own quizzes
> (share_my_quizzes, share_close_quiz). Live: a fresh browser at `/try/quiz` made "How well do you know
> Ada?" with no account, got its link, and the next step showed "Sign up free to make another".

A guest (temporary account) gets **one quiz and one group** to try (a teacher's group and its first quiz
count as one use each). The next asks them to sign up (`share_sign_up_to_continue`,
`Group.sign_up_to_continue`); signing up moves what they made (share_claim, _try_01). Replaces _try_01's
3-a-day and 3-group guest allowance.

Rollback: `_try_02_first_use.rollback.sql`, `_try_02b_guest_lists.rollback.sql`.
