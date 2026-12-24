# _bank_03_practice_split (applied 24 Dec 2026)

Owner, 24 Dec 2026: "publish the questions, practice and all so academix is more than enough for the next six month".

`bank_publish(p_admin, p_topic, p_skip_review DEFAULT false, p_practice_share DEFAULT 0.2)`:
- 20% of each topic goes to the **practice** bank (free practice for everyone), the rest to **paid** games; chosen by
  each draft's id, so a republish after the reset gives the same split.
- `p_skip_review` publishes every passed, unrejected draft whatever the topic's spot-check state.

**Published 24 Dec 2026** with `p_skip_review = true` (the database holds only test accounts): 14,080 questions in 32
topics, 11,248 paid and 2,832 practice; checked that a player is served them (Biology: 402 for paid games, 101 for
practice). Run it again as the drafting run finishes the other topics; it never publishes a question twice.
At launch the reset clears these and `bank_publish` runs again: with the review (reviewed topics only) or with
`p_skip_review` if the owner says so.
