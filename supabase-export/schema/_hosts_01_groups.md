# _hosts_01: groups and group quizzes (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "queue all and do", applied after the dry run). Precheck: share_create_quiz
> and share_start matched the mirror (md5); no group tables yet. Dry run
> `DRYRUN_OK group=created,joined-by-play,joined-by-code,left,closed board=1 old_call=ok`. Post-check: tables
> closed to direct reads, `anon` cannot read a group, the old three-argument share_create_quiz is gone and
> the four-argument one answers old calls. Live (test account): a group made, its page, the maker "For
> <group>", the group closed.

ACADEMIX_PLAN 5.4j steps 1-2. A host keeps a named group (Class 3B, Youth Fellowship); a shared quiz can be
made for the group (`share_create_quiz(..., p_group_id)`, owner only); **playing a group's quiz joins the
group** (share_start), so hosts just share the quiz link; others join with the group's code
(`share_group_join`). `share_group_get` gives members the quizzes and a leaderboard over all of them (right
answers, then time); only the host sees the join code. `share_my_groups`, `share_group_create` (20 open groups
at most), `share_group_leave` (a member leaves; the host closes it; quizzes and scores stay). No money here:
rewards are `_hosts_02`.

Rollback: `_hosts_01_groups.rollback.sql` (restores both functions; groups and members stay).
