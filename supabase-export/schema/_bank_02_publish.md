# _bank_02_publish (applied 23 Dec 2026)

`bank_publish(p_admin uuid, p_topic uuid DEFAULT NULL)`, service role only, run by hand after the launch reset
(`_reset_launch.md`). It moves the launch bank (`_bank_01`) into the real tables:

- The three groups become topic categories (School subjects, Nigeria, General knowledge), made once and remembered
  in `question_bank_category_table`; the 50 bank topics become topics (`bank_topic_published_topic_id`).
- Each publishable draft becomes a one-choice question (45 s, 60 s when hard) in the paid bank, approved and public,
  created and reviewed by the administrator, with its explanation, the reviewer's source and four options.
  Controls are built from the reference tables (`save_control_details`), as the question form builds them.
- Publishable: a topic approved on its sample, every passed draft not rejected; a topic under a full check, only
  drafts a person approved or fixed; a topic still on its sample, nothing.
- Safe to run again: published ids are kept on the bank rows; ids whose question no longer exists (after the reset)
  are cleared first, so those drafts go out again.

Files: `.test.sql` (both kinds of topic, twice, a simulated reset, the shape of a published question; rolled back).
The first apply had an alias clash (`d` against the loop record) and was replaced within minutes, before any call.
