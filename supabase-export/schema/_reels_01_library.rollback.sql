-- The files stay in the bucket (delete the bucket in the dashboard); Instagram's key is blanked.
BEGIN;
DROP FUNCTION public.reel_job_take(text, boolean), public.reel_job_say(text, uuid, text, text, boolean, text), public.reel_job_key(text, text, int), public.reel_connect(text, text, text), public.reel_daily(boolean, boolean), public.reel_post(text, text, text, text),
  public.reel_remove(text), public.reel_save(jsonb), public.reel_desk(), public._reel_put(jsonb, uuid), public._reel_worker(text), public._reel_key(text, text);
DROP TABLE public.reel_post_table, public.reel_setting_table, public.reel_table;
DROP POLICY IF EXISTS reels_add ON storage.objects; DROP FUNCTION public.reel_may_add();
SELECT vault.update_secret(id, 'none') FROM vault.secrets WHERE name IN ('instagram_key', 'reel_worker_key');
NOTIFY pgrst, 'reload schema';
COMMIT;
