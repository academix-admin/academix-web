-- _friends_01 ROLLBACK: back to one-way friends (fetch_friends, untouched, still lists who you invited).
-- Drops every friendship and request.
BEGIN;
DROP TRIGGER IF EXISTS trg_friend_on_referral ON public.users_table;
DROP FUNCTION IF EXISTS public.friends_list(text, timestamptz, uuid, text, integer);
DROP FUNCTION IF EXISTS public.friend_request(uuid);
DROP FUNCTION IF EXISTS public.friend_respond(uuid, boolean);
DROP FUNCTION IF EXISTS public.friend_remove(uuid);
DROP FUNCTION IF EXISTS public._friend_row(uuid, uuid, text, uuid, timestamptz, text);
DROP FUNCTION IF EXISTS public._friends_account();
DROP FUNCTION IF EXISTS public.trg_fn_friend_on_referral();
DROP TABLE IF EXISTS public.friend_table;
COMMIT;
