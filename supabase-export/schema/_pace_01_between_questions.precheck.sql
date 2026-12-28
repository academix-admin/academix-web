-- One row, both true: the live functions are the ones this change was written from.
SELECT (SELECT md5(replace(prosrc, chr(13), '')) FROM pg_proc WHERE oid = 'public.share_start(text,text)'::regprocedure) = '9fa7cc8433bd9079856d0f8483529770' AS start_same,
  (SELECT md5(replace(prosrc, chr(13), '')) FROM pg_proc WHERE oid = 'public.share_answer(uuid,uuid)'::regprocedure) = '2dc8828e3232a82e1c08807bd66069d3' AS answer_same;
