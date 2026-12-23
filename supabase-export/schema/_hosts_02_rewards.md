# _hosts_02: rewards on group and shared quizzes, cash or play credit (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "Apply it"; "cash reward or funded play credit"). Precheck: no reward
> tables; payment and play-credit helpers present; no triggers on attempts. Dry run
> `DRYRUN_OK fund=200+fee.. adult=cash100 minor=credit third=none second_fee=20 guest_pending->expired refund=200`.
> Post-check: 3 triggers on; `anon` cannot fund; the money helpers and tables have no grants.
> `_hosts_02b`: `share_reward_status` also for visitors (before they play; no personal data without a session).
> **Real money check (test account):** 15,314.27 before; a 2 x 50 cash reward put up (first reward, no fee):
> 15,214.27; the public page showed "Win 50 cash: first 2 to score 80% or more, 2 places left"; the quiz
> closed: 15,314.27, refunded 100.

ACADEMIX_PLAN 5.4j step 1 rewards and §10.2. The host funds a reward from their balance right after
publishing, before anyone plays (`share_reward_fund`): cash or play credit, an amount each (50+), 1-500
winners, a pass mark of 50-100%. The first reward quiz is free; later ones add 10%, kept (§10.2).
`share_reward_quote` shows the cost first. Winners: the first N to reach the pass mark (§10.4), by trigger
when a play finishes; an account is paid at once (cash to the balance, or play credit for 30 days), a guest
when their plays move to an account (`share_claim`). **Cash is 18+ (D8):** a cash winner under 18, or with no
readable date of birth, gets play credit instead. When the quiz closes, guests who never signed up lose the
place and the unwon amount goes back to the host. Money uses the pool flow's own calls: a quiz-type payment
settled at once to take, a participation payment to pay (as a released prize). Statements show these as
quiz and participation entries.

Rollback: `_hosts_02_rewards.rollback.sql` (drops the triggers and public functions; tables and helpers stay;
close open reward quizzes first so their funds go back).
