-- =====================================================================================
-- Database tests for 02_migration.sql (creator counts). Run as postgres after 02.
-- ONE transaction, ROLLED BACK; the functions only read.
--
-- For every category and topic on live that holds content by more than one creator, the counts
-- the by-id functions return (identical to the list rows, checked by the route-by-id tests) are
-- compared with counts recomputed straight from the *_created_by maps, from the side of each
-- creator involved. A creator who cannot see the record gets NULL by design; that is reported as
-- INFO, not as a pass.
-- =====================================================================================

BEGIN;

CREATE TEMP TABLE _results (n serial, outcome text, label text);
GRANT INSERT, SELECT ON _results TO PUBLIC;
GRANT USAGE ON SEQUENCE _results_n_seq TO PUBLIC;

CREATE FUNCTION pg_temp.run_as(p_role text, p_sub text, p_sql text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('role', p_role, 'sub', p_sub)::text, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(p_sub, ''), true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
  -- gate_check takes a signed-in caller's country from cf-ipcountry: send the member's own.
  PERFORM set_config('request.headers', coalesce((
    SELECT json_build_object('cf-ipcountry', upper(ct.country_two_iso_code))::text
    FROM public.users_table ut JOIN public.country_table ct ON ct.country_id = ut.country_id
    WHERE ut.users_id = p_sub::uuid), '{}'), true);
  EXECUTE format('SET LOCAL ROLE %I', p_role);
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := 'ERR:' || SQLSTATE;
  END;
  RESET ROLE;
  PERFORM set_config('request.headers', '', true);
  RETURN v;
END
$f$;

CREATE FUNCTION pg_temp.expect(p_label text, p_got text, p_want text) RETURNS void
LANGUAGE sql AS $f$
  INSERT INTO _results (outcome, label)
  VALUES (CASE WHEN p_got IS NOT DISTINCT FROM p_want THEN 'PASS' ELSE 'FAIL' END,
          p_label || ' [want ' || coalesce(p_want, 'NULL') || ', got ' || coalesce(p_got, 'NULL') || ']');
$f$;

CREATE FUNCTION pg_temp.info(p_label text) RETURNS void
LANGUAGE sql AS $f$ INSERT INTO _results (outcome, label) VALUES ('INFO', p_label); $f$;

-- The language the creator library reads a member's content in (as the functions do).
CREATE FUNCTION pg_temp.own_locale(p_user uuid) RETURNS text
LANGUAGE sql AS $f$
  SELECT coalesce(lower(coalesce(CASE WHEN ut.translation_language_verified THEN tlt.language_code END, lt.language_code)), 'en')
  FROM public.users_table ut
  LEFT JOIN public.language_table lt ON lt.language_id = ut.language_id
  LEFT JOIN public.language_table tlt ON tlt.language_id = ut.translation_language_id
  WHERE ut.users_id = p_user;
$f$;

CREATE FUNCTION pg_temp.made_by(p_map jsonb, p_user uuid) RETURNS boolean
LANGUAGE sql AS $f$
  SELECT (SELECT translation::uuid FROM public.translate(p_map, pg_temp.own_locale(p_user))) = p_user;
$f$;

DO $tests$
DECLARE
  r      record;
  v      text;
  n_cat  int := 0;
  n_top  int := 0;
BEGIN
  -- ---- A. Categories with topics or questions by more than one creator ------------------------
  FOR r IN
    WITH makers AS (
      SELECT t.topic_category_id AS cid, (SELECT value FROM jsonb_each_text(t.topics_created_by) LIMIT 1)::uuid AS uid
      FROM public.topics_table t
      UNION
      SELECT t.topic_category_id, (SELECT value FROM jsonb_each_text(q.questions_created_by) LIMIT 1)::uuid
      FROM public.questions_table q JOIN public.topics_table t ON t.topics_id = q.topics_id
      UNION
      SELECT c.topic_category_id, (SELECT value FROM jsonb_each_text(c.topic_category_created_by) LIMIT 1)::uuid
      FROM public.topic_category_table c
    ), mixed AS (SELECT cid FROM makers GROUP BY cid HAVING count(DISTINCT uid) > 1)
    SELECT m.cid, m.uid FROM makers m JOIN mixed USING (cid)
    WHERE EXISTS (SELECT 1 FROM public.users_table WHERE users_id = m.uid)
    ORDER BY m.cid, m.uid
    LIMIT 40
  LOOP
    v := pg_temp.run_as('authenticated', r.uid::text,
      format($q$SELECT public.get_category_by_id('en', %L)::text$q$, r.cid));
    IF v IS NULL THEN
      PERFORM pg_temp.info(format('category %s: hidden from creator %s (visibility)', r.cid, r.uid));
      CONTINUE;
    END IF;
    n_cat := n_cat + 1;
    PERFORM pg_temp.expect(format('A%s category %s, creator %s: user_created_topic', n_cat, r.cid, r.uid),
      v::jsonb->>'user_created_topic',
      (SELECT count(*)::text FROM public.topics_table t WHERE t.topic_category_id = r.cid AND pg_temp.made_by(t.topics_created_by, r.uid)));
    PERFORM pg_temp.expect(format('A%s category %s, creator %s: user_created_question', n_cat, r.cid, r.uid),
      v::jsonb->>'user_created_question',
      (SELECT count(*)::text FROM public.questions_table q JOIN public.topics_table t ON t.topics_id = q.topics_id
       WHERE t.topic_category_id = r.cid AND pg_temp.made_by(q.questions_created_by, r.uid)));
  END LOOP;

  -- ---- B. Topics with questions by more than one creator ---------------------------------------
  FOR r IN
    WITH makers AS (
      SELECT q.topics_id AS tid, (SELECT value FROM jsonb_each_text(q.questions_created_by) LIMIT 1)::uuid AS uid
      FROM public.questions_table q
      UNION
      SELECT t.topics_id, (SELECT value FROM jsonb_each_text(t.topics_created_by) LIMIT 1)::uuid FROM public.topics_table t
    ), mixed AS (SELECT tid FROM makers GROUP BY tid HAVING count(DISTINCT uid) > 1)
    SELECT m.tid, m.uid FROM makers m JOIN mixed USING (tid)
    WHERE EXISTS (SELECT 1 FROM public.users_table WHERE users_id = m.uid)
    ORDER BY m.tid, m.uid
    LIMIT 40
  LOOP
    v := pg_temp.run_as('authenticated', r.uid::text,
      format($q$SELECT public.get_topic_by_id('en', %L)::text$q$, r.tid));
    IF v IS NULL THEN
      PERFORM pg_temp.info(format('topic %s: hidden from creator %s (visibility)', r.tid, r.uid));
      CONTINUE;
    END IF;
    n_top := n_top + 1;
    PERFORM pg_temp.expect(format('B%s topic %s, creator %s: user_created_question', n_top, r.tid, r.uid),
      v::jsonb->>'user_created_question',
      (SELECT count(*)::text FROM public.questions_table q WHERE q.topics_id = r.tid AND pg_temp.made_by(q.questions_created_by, r.uid)));
    PERFORM pg_temp.expect(format('B%s topic %s: general_questions unchanged (all questions)', n_top, r.tid),
      v::jsonb->>'general_questions',
      (SELECT count(*)::text FROM public.questions_table q WHERE q.topics_id = r.tid));
  END LOOP;

  IF n_cat = 0 THEN PERFORM pg_temp.info('A: no mixed category visible to its creators'); END IF;
  IF n_top = 0 THEN PERFORM pg_temp.info('B: no mixed topic visible to its creators'); END IF;
END
$tests$;

-- ---- Report ----------------------------------------------------------------------------------
SELECT outcome, label FROM _results ORDER BY n;
SELECT CASE WHEN count(*) FILTER (WHERE outcome = 'FAIL') = 0
            THEN 'ALL ' || count(*) FILTER (WHERE outcome = 'PASS') || ' PASSED, '
                 || count(*) FILTER (WHERE outcome = 'INFO') || ' info'
            ELSE count(*) FILTER (WHERE outcome = 'FAIL') || ' FAILED of ' || count(*) END AS summary
FROM _results;

ROLLBACK;
