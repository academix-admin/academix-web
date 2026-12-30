-- schema:   public
-- function: reel_post(p_reel text, p_place text, p_do text, p_url text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_post(p_reel text, p_place text, p_do text, p_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF NOT EXISTS (SELECT 1 FROM reel_table WHERE reel = p_reel AND gone_at IS NULL) THEN RETURN '{"status": "Reel.gone"}'; END IF;
  IF p_do IN ('line', 'now') THEN
    IF p_place <> 'instagram' THEN RETURN '{"status": "Reel.by_hand_only"}'; END IF;
    IF (SELECT instagram_id IS NULL FROM reel_setting_table) THEN RETURN '{"status": "Reel.not_connected"}'; END IF;
    UPDATE reel_post_table SET state = p_do, asked_by = auth.uid(), asked_at = now() WHERE reel = p_reel AND place = p_place AND state IN ('line', 'now');
    IF NOT FOUND THEN
      INSERT INTO reel_post_table (reel, place, state, asked_by) VALUES (p_reel, p_place, p_do, auth.uid()) ON CONFLICT DO NOTHING;
      IF NOT FOUND THEN RETURN '{"status": "Reel.already"}'; END IF;
    END IF;
  ELSIF p_do = 'out' THEN DELETE FROM reel_post_table WHERE reel = p_reel AND place = p_place AND state IN ('line', 'now');
  ELSIF p_do = 'hand' THEN
    DELETE FROM reel_post_table WHERE reel = p_reel AND place = p_place AND state IN ('line', 'now');
    INSERT INTO reel_post_table (reel, place, state, by_hand, url, asked_by, done_at) VALUES (p_reel, p_place, 'posted', true, CASE WHEN p_url ~ '^https://' THEN left(p_url, 300) END, auth.uid(), now()) ON CONFLICT DO NOTHING;
    IF NOT FOUND THEN RETURN '{"status": "Reel.already"}'; END IF;
  ELSIF p_do = 'unhand' THEN DELETE FROM reel_post_table WHERE reel = p_reel AND place = p_place AND state = 'posted' AND by_hand;
  ELSE RETURN '{"status": "Reel.bad"}'; END IF;
  RETURN '{"status": "Reel.ok"}';
EXCEPTION WHEN check_violation THEN RETURN '{"status": "Reel.bad"}';
END $function$

