-- =====================================================================================
-- Database tests for 02_migration.sql (route by id).
-- Run as postgres in the SQL editor after 02. Everything runs in ONE transaction that is ROLLED
-- BACK, and the functions only read, so nothing changes.
--
-- The tests use the real data (all dummy accounts, per the owner). Each call runs as the real
-- client role with the JWT claims PostgREST would set, so grants and gate_check are exercised.
-- The core test is equivalence: for records the lists return to a member, the by-id function
-- returns the identical row to that member; and for a member the list would not show the record
-- to, it returns NULL. A test with no suitable data is reported as SKIP, not PASS.
-- =====================================================================================

BEGIN;

CREATE TEMP TABLE _results (n serial, outcome text, label text);
GRANT INSERT, SELECT ON _results TO PUBLIC;
GRANT USAGE ON SEQUENCE _results_n_seq TO PUBLIC;

-- Runs p_sql as p_role (with sub = p_sub when given); returns its first value as text, or
-- 'ERR:<sqlstate>' if it raised.
CREATE FUNCTION pg_temp.run_as(p_role text, p_sub text, p_sql text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN p_sub IS NULL THEN json_build_object('role', p_role)::text
         ELSE json_build_object('role', p_role, 'sub', p_sub)::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(p_sub, ''), true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
  EXECUTE format('SET LOCAL ROLE %I', p_role);
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := 'ERR:' || SQLSTATE;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', '', true);
  RETURN v;
END
$f$;

CREATE FUNCTION pg_temp.expect(p_label text, p_got text, p_want text) RETURNS void
LANGUAGE sql AS $f$
  INSERT INTO _results (outcome, label)
  VALUES (CASE WHEN p_got IS NOT DISTINCT FROM p_want THEN 'PASS' ELSE 'FAIL' END,
          p_label || ' [want ' || coalesce(left(p_want, 80), 'NULL') || ', got ' || coalesce(left(p_got, 80), 'NULL') || ']');
$f$;

CREATE FUNCTION pg_temp.skip(p_label text) RETURNS void
LANGUAGE sql AS $f$
  INSERT INTO _results (outcome, label) VALUES ('SKIP', p_label || ' (no suitable data)');
$f$;

-- The member's registered language code, which the by-id functions and lists fall back to.
CREATE FUNCTION pg_temp.lang_of(p_user uuid) RETURNS text
LANGUAGE sql AS $f$
  SELECT coalesce(lower(lt.language_code), 'en')
  FROM public.users_table ut LEFT JOIN public.language_table lt ON lt.language_id = ut.language_id
  WHERE ut.users_id = p_user;
$f$;

DO $tests$
DECLARE
  any_user  uuid := (SELECT users_id FROM public.users_table ORDER BY users_created_at LIMIT 1);
  r         record;
  v_lang    text;
  v_list    text;
  v_one     text;
  v_outsider uuid;
  tab       text;
  n_cat     int := 0;
  n_top     int := 0;
  n_quiz    int := 0;
BEGIN
  -- ---- A. Who may call ------------------------------------------------------------------------
  PERFORM pg_temp.expect('A1 anon cannot call get_category_by_id',
    pg_temp.run_as('anon', NULL, $q$SELECT public.get_category_by_id('en', gen_random_uuid())::text$q$), 'ERR:42501');
  PERFORM pg_temp.expect('A2 anon cannot call get_topic_by_id',
    pg_temp.run_as('anon', NULL, $q$SELECT public.get_topic_by_id('en', gen_random_uuid())::text$q$), 'ERR:42501');
  PERFORM pg_temp.expect('A3 anon cannot call get_quiz_topic_by_id',
    pg_temp.run_as('anon', NULL, $q$SELECT public.get_quiz_topic_by_id('en', gen_random_uuid())::text$q$), 'ERR:42501');

  -- ---- B. Unknown and missing ids give NULL ---------------------------------------------------
  IF any_user IS NULL THEN
    PERFORM pg_temp.skip('B unknown ids');
  ELSE
    PERFORM pg_temp.expect('B1 an unknown category id gives NULL',
      pg_temp.run_as('authenticated', any_user::text, $q$SELECT public.get_category_by_id('en', gen_random_uuid())::text$q$), NULL);
    PERFORM pg_temp.expect('B2 an unknown topic id gives NULL',
      pg_temp.run_as('authenticated', any_user::text, $q$SELECT public.get_topic_by_id('en', gen_random_uuid())::text$q$), NULL);
    PERFORM pg_temp.expect('B3 an unknown quiz id gives NULL',
      pg_temp.run_as('authenticated', any_user::text, $q$SELECT public.get_quiz_topic_by_id('en', gen_random_uuid())::text$q$), NULL);
    PERFORM pg_temp.expect('B4 a NULL id gives NULL',
      pg_temp.run_as('authenticated', any_user::text, $q$SELECT public.get_category_by_id('en', NULL)::text$q$), NULL);
  END IF;

  -- ---- C. Categories: the same row as the creator's own list; hidden from an outsider ----------
  FOR r IN
    SELECT tct.topic_category_id AS id,
           (SELECT value FROM jsonb_each_text(tct.topic_category_created_by) LIMIT 1)::uuid AS owner
    FROM public.topic_category_table tct
    WHERE tct.topic_category_created_by IS NOT NULL AND tct.topic_category_created_by <> '{}'::jsonb
    ORDER BY tct.topic_category_updated_at DESC NULLS LAST
    LIMIT 5
  LOOP
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = r.owner);
    v_lang := pg_temp.lang_of(r.owner);
    v_list := NULL;
    FOREACH tab IN ARRAY ARRAY['recent', 'favourite', 'private'] LOOP
      v_list := pg_temp.run_as('authenticated', r.owner::text, format(
        $q$SELECT (SELECT x FROM public.fetch_categories(%L, %L, 1000, '{}'::jsonb) x
                   WHERE x->>'topic_category_id' = %L LIMIT 1)::text$q$, v_lang, tab, r.id));
      EXIT WHEN v_list IS NOT NULL;
    END LOOP;
    CONTINUE WHEN v_list IS NULL OR v_list LIKE 'ERR:%';
    n_cat := n_cat + 1;
    v_one := pg_temp.run_as('authenticated', r.owner::text,
      format($q$SELECT public.get_category_by_id(%L, %L)::text$q$, v_lang, r.id));
    PERFORM pg_temp.expect(format('C%s category %s: by id = the owner''s list row', n_cat, r.id),
      (v_one::jsonb = v_list::jsonb)::text, 'true');

    SELECT ut.users_id INTO v_outsider FROM public.users_table ut
    WHERE ut.users_id <> r.owner
      AND NOT public.permission_checker(r.owner, ut.users_id)
      AND ut.users_id::text <> coalesce((SELECT value FROM jsonb_each_text(
            (SELECT topic_category_reviewed_by FROM public.topic_category_table WHERE topic_category_id = r.id)) LIMIT 1), '')
    LIMIT 1;
    IF v_outsider IS NOT NULL THEN
      PERFORM pg_temp.expect(format('C%s category %s: hidden from a member the list hides it from', n_cat, r.id),
        pg_temp.run_as('authenticated', v_outsider::text,
          format($q$SELECT public.get_category_by_id(%L, %L)::text$q$, v_lang, r.id)), NULL);
    END IF;
  END LOOP;
  IF n_cat = 0 THEN PERFORM pg_temp.skip('C categories'); END IF;

  -- ---- D. Topics: the same row as the creator's own list; hidden from an outsider --------------
  FOR r IN
    SELECT tt.topics_id AS id, tt.topic_category_id AS category,
           (SELECT value FROM jsonb_each_text(tt.topics_created_by) LIMIT 1)::uuid AS owner
    FROM public.topics_table tt
    WHERE tt.topics_created_by IS NOT NULL AND tt.topics_created_by <> '{}'::jsonb
    ORDER BY tt.topics_updated_at DESC NULLS LAST
    LIMIT 5
  LOOP
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = r.owner);
    v_lang := pg_temp.lang_of(r.owner);
    v_list := NULL;
    FOREACH tab IN ARRAY ARRAY['recent', 'favourite', 'private'] LOOP
      v_list := pg_temp.run_as('authenticated', r.owner::text, format(
        $q$SELECT (SELECT x FROM public.fetch_topics(%L, 1000, '{}'::jsonb, %L, %L) x
                   WHERE x->>'topics_id' = %L LIMIT 1)::text$q$, v_lang, tab, r.category, r.id));
      EXIT WHEN v_list IS NOT NULL;
    END LOOP;
    CONTINUE WHEN v_list IS NULL OR v_list LIKE 'ERR:%';
    n_top := n_top + 1;
    v_one := pg_temp.run_as('authenticated', r.owner::text,
      format($q$SELECT public.get_topic_by_id(%L, %L)::text$q$, v_lang, r.id));
    PERFORM pg_temp.expect(format('D%s topic %s: by id = the owner''s list row', n_top, r.id),
      (v_one::jsonb = v_list::jsonb)::text, 'true');

    SELECT ut.users_id INTO v_outsider FROM public.users_table ut
    WHERE ut.users_id <> r.owner
      AND NOT public.permission_checker(r.owner, ut.users_id)
      AND ut.users_id::text <> coalesce((SELECT value FROM jsonb_each_text(
            (SELECT topics_reviewed_by FROM public.topics_table WHERE topics_id = r.id)) LIMIT 1), '')
    LIMIT 1;
    IF v_outsider IS NOT NULL THEN
      PERFORM pg_temp.expect(format('D%s topic %s: hidden from a member the list hides it from', n_top, r.id),
        pg_temp.run_as('authenticated', v_outsider::text,
          format($q$SELECT public.get_topic_by_id(%L, %L)::text$q$, v_lang, r.id)), NULL);
    END IF;
  END LOOP;
  IF n_top = 0 THEN PERFORM pg_temp.skip('D topics'); END IF;

  -- ---- E. Quizzes: the same row as the explore list, and as the active quiz -------------------
  FOR r IN SELECT ut.users_id AS uid FROM public.users_table ut WHERE ut.users_active
           ORDER BY ut.users_created_at LIMIT 10
  LOOP
    v_lang := pg_temp.lang_of(r.uid);
    FOREACH tab IN ARRAY ARRAY['public', 'personalized', 'creator'] LOOP
      v_list := pg_temp.run_as('authenticated', r.uid::text, format(
        $q$SELECT (SELECT x FROM public.fetch_available_quizzes(%L, %L, 1, '{}'::jsonb) x LIMIT 1)::text$q$, v_lang, tab));
      CONTINUE WHEN v_list IS NULL OR v_list LIKE 'ERR:%';
      n_quiz := n_quiz + 1;
      v_one := pg_temp.run_as('authenticated', r.uid::text, format(
        $q$SELECT public.get_quiz_topic_by_id(%L, %L)::text$q$, v_lang, v_list::jsonb->>'topics_id'));
      PERFORM pg_temp.expect(format('E%s quiz %s (%s tab): by id = the explore row', n_quiz, v_list::jsonb->>'topics_id', tab),
        (v_one::jsonb = v_list::jsonb)::text, 'true');
      EXIT WHEN n_quiz >= 6;
    END LOOP;
    -- the active quiz, which the explore list leaves out
    v_list := pg_temp.run_as('authenticated', r.uid::text, format($q$SELECT public.get_active_quiz(NULL, %L)::text$q$, v_lang));
    IF v_list IS NOT NULL AND v_list NOT LIKE 'ERR:%' THEN
      n_quiz := n_quiz + 1;
      v_one := pg_temp.run_as('authenticated', r.uid::text, format(
        $q$SELECT public.get_quiz_topic_by_id(%L, %L)::text$q$, v_lang, v_list::jsonb->>'topics_id'));
      PERFORM pg_temp.expect(format('E%s active quiz %s: by id = get_active_quiz', n_quiz, v_list::jsonb->>'topics_id'),
        (v_one::jsonb = v_list::jsonb)::text, 'true');
    END IF;
    EXIT WHEN n_quiz >= 8;
  END LOOP;
  IF n_quiz = 0 THEN PERFORM pg_temp.skip('E quizzes'); END IF;
END
$tests$;

-- ---- Report ----------------------------------------------------------------------------------
SELECT outcome, label FROM _results ORDER BY n;
SELECT CASE WHEN count(*) FILTER (WHERE outcome = 'FAIL') = 0
            THEN 'ALL ' || count(*) FILTER (WHERE outcome = 'PASS') || ' PASSED, '
                 || count(*) FILTER (WHERE outcome = 'SKIP') || ' skipped'
            ELSE count(*) FILTER (WHERE outcome = 'FAIL') || ' FAILED of ' || count(*) END AS summary
FROM _results;

ROLLBACK;
