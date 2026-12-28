-- One row. The first two say this file was written from what is live; the rest is how many today are longer than the new caps (they stay).
SELECT md5(pg_get_functiondef('public.submit_question_content'::regproc)) AS question_now, md5(pg_get_functiondef('public.translate_save'::regproc)) AS translate_now,
  (SELECT count(*) FROM questions_table q, jsonb_each_text(q.questions_identity) t WHERE length(t.value) > 160) AS long_questions,
  (SELECT count(*) FROM options_table o, jsonb_each_text(o.options_identity) t WHERE length(t.value) > 60) AS long_answers;
