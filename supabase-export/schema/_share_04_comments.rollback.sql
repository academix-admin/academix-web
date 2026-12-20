-- Rollback for _share_04_comments.sql. Removes comments and their reports.
BEGIN;
DROP FUNCTION IF EXISTS public.share_hide_comment(uuid);
DROP FUNCTION IF EXISTS public.share_report_comment(uuid);
DROP FUNCTION IF EXISTS public.share_post_comment(text, text);
DROP FUNCTION IF EXISTS public.share_comments(text, timestamptz, uuid, integer);
DROP FUNCTION IF EXISTS public._share_account();
DROP TABLE IF EXISTS public.share_comment_report_table;
DROP TABLE IF EXISTS public.share_comment_table;
COMMIT;
NOTIFY pgrst, 'reload schema';
