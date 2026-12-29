# _staff_01_jobs: people on the team who are not administrators (29 Dec 2026)

> **Not applied yet.** Passes on the local copy (applied, tested, rolled back, applied again). Before applying: run the precheck and
> compare each md5 with the mirror. Then change the `magic_link` email (`build_templates.py --apply --only magic_link`), then deploy management.

An administrator gives a person jobs, on the Team tab of the management site. The database lets them see and decide only those.

| Job | What it opens |
|---|---|
| help | messages, as before (`help_agent_table`) |
| creators | verified marks, quizzes asking for a check, taking a quiz down |
| questions | reported answers. Taking out a question a paid game used pays players, so it needs an administrator |
| adverts | adverts waiting for a check |
| numbers | growth, read only |

- **Two steps.** `_may(job)` needs a sign-in made by a code (`amr` holds `otp`) and a right password within twelve hours (`staff_step`). An administrator passes as before.
  The messages job keeps its old rule in the database: only the management site asks for its code.
- **Never by staff:** prizes, the question bank, money, the team.
- **Who can join:** 18 or over, with an email on the account. Every change is kept in `staff_change_table`.
- **Taking a wrong answer out** gives each person who reported it 100 play credit, as it did for administrators, under the name of whoever decided.
- **Also fixed:** `help_agent_save` looked usernames up without their `@`, so nobody could be added.
