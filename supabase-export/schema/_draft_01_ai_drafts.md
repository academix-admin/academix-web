# _draft_01_ai_drafts — AI drafts that a person checks, edits and signs (R4)

Owner, 23 Dec 2026: "AI drafts, people sign" (decision R4), to fill the question bank before launch.

## Database (applied 23 Dec)

- `question_draft_context(p_user_id, p_topic_id)`, service role only: may this person draft here
  (`assert_can_contribute`), the topic in their language, its latest 60 questions (so drafts don't repeat
  them), drafts used in 24 hours and the limit (30).
- `question_draft_log(p_user_id, p_topic_id, p_drafts)` and `question_draft_log_table` (RLS on, no grants).

## Lambda `submit_question_content` (eu-north-1)

- New `action: 'draft'` (same API, same authorizer): 1 to 5 drafts from the model in the creator's
  language; each kept only with a question, four distinct options and exactly one right answer, not
  already in the topic; options shuffled. Nothing is saved. Response `Draft.ok | limit | not_allowed | none`.
- Eden AI moved to v3 the same day: the new `sk-eden-` key works only on `/v3/chat/completions`
  (OpenAI style). The checker and the drafter both use it (`EDENAI_URL` set to v3, model `openai/gpt-4o`).
  Checked live: a draft returned three questions; a nonsense question was refused (R1, R2, R3).
- Rollback zips in the scratchpad: `rollback_before_draft.zip` (checker before drafts).

## Apps

Add a question: "Draft with AI" lists three drafts; "Use this draft" fills the question, options and
explanation; the source stays the creator's to write (the model's hint is shown); a used draft needs the
tick "I checked every fact against my source" before it can be sent. The checker and reviewer follow as
for any question.
