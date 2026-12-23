# _bank_01_question_bank (applied 23 Dec 2026; owner: "Mixed" topics, "Spot-check" review)

The launch question bank waits here until launch. The reset keeps these two tables (`_reset_launch.md`); after it,
approved questions are published into topics, questions and options, credited to Academix (the administrator).

- `question_bank_topic_table`: 50 topics (20 school subjects, 15 on Nigeria, 15 general; no religion or current
  affairs), audience, 12 subtopics each, target 500, review state `sample` | `full` | `approved`.
- `question_bank_draft_table`: every draft, its four shuffled options, the two blind judges' verdicts
  (DeepSeek, Mistral Small) and `passed` (both picked the keyed answer and flagged nothing). A trigger draws one in
  ten passed drafts for a person's spot-check.
- Review, examiners only (`_is_examiner`): `bank_overview()`, `bank_review_queue(topic, limit)`,
  `bank_review_decide(draft, approve|fix|reject, ...)`. A rejection in a topic's sample turns the topic to a full
  check; a topic whose sample is all checked without a rejection is approved. Web: Profile > Question bank.
- Users cannot read the tables (RLS on, no grants); only the functions above and the service role.

The drafting run lives outside git (`scratchpad/bank/run.mjs`, topics in `topics.mjs`): resumable, Eden AI v3,
gpt-4o-mini drafts 10 at a time per subtopic, spend from Eden's own cost figures with a hard stop at $7.00 of the
owner's $8. Pilot: about 79% of drafts pass the judges; about $0.00013 per passing question.

Still to build: `bank_publish` for after the reset (topics, questions, options, credited to the administrator).
