# _grow_01_desk: the growth desk (prepared 30 Dec 2026, NOT applied)

The owner, 30 Dec: "academix management and academix ... do things autonomously with supervision". Management gets a **Growth** tab.

**Links.** Each advert, reel, school or person gets its own link, `academix4u.com/play?via=name`. The desk shows how many opened it, how many were new, how many played and how many came back a day later.
The website keeps the first link on the person's device for 30 days, so signing up later still counts.

**Plays.** Every evening at 5:30 (Lagos) the database looks for people a message would help, and proposes it.

| Play | Who | Opens |
|---|---|---|
| `share_again` | three or more people played their quiz this week | their quizzes |
| `make_one` | played three quizzes this month, never made one | make a quiz |
| `how_is_it` | here on three different days in two weeks, asked once ever | write to us |

- **Who decides:** each play is Off, Ask me (how all three start) or By itself. Only an administrator changes or approves. A proposal nobody answers in two days is dropped.
- **Never too much:** one message in seven days for one person, whatever the play; 200 people a day for each play (`per_day`).
- **Does it work?** With 20 people or more, one in ten is left out. The desk compares who came back within three days. A play running by itself goes back to asking when the people it told came back no more than those it left out.
- **Never:** money or credit, guests, anyone outside Academix, or names on the desk.

Messages go to Notifications on the website and in the app (kind `grow`). A copy of the app from before this change leaves them out. They do **not** go out by push, email or WhatsApp:
that needs people's yes first (XIII.4).

Order: precheck, apply, refresh the mirror, then push the website, management and app. Undo: `_grow_01_desk.rollback.sql`.
