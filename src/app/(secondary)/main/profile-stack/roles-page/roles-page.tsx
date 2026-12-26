'use client';

import { useEffect, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './roles-page.module.css';
import cols from '@/styles/page-columns.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav, Scaffold } from '@academix-admin/navigation-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Header } from '@academix-admin/header';
import { useUserData } from '@/lib/stacks/user-stack';
import { UserData } from '@/models/user-data';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import { ensureSession } from '@/utils/checkers';
import { displayRoleName } from '@/utils/roleLadder';
import { roleChanged } from '@/lib/stacks/effects';

/**
 * Roles: the ladder (ACADEMIX_PLAN Part VIII section 3). Roles are earned, never bought.
 *
 * Everything shown comes from `get_role_ladder`, which derives the caller from the JWT and computes
 * each rule's current value and whether it is met. The client never decides eligibility: the
 * button only appears when the server says `role_eligible`, and `claim_role` checks again.
 */
type RoleRoute = 'RoleRoute.signup' | 'RoleRoute.earn' | 'RoleRoute.verify' | 'RoleRoute.invite';

interface RoleRule { kind: string; target: number; current: number; met: boolean }

interface LadderRole {
  roles_id: string;
  roles_checker: string;
  roles_level: number;
  roles_identity: string;
  roles_perks: string[] | null;
  role_route: RoleRoute;
  role_rules: RoleRule[];
  role_is_current: boolean;
  role_eligible: boolean;
}

interface RoleLadder {
  current_roles_id: string;
  current_role_active: boolean;
  metrics: Record<string, number>;
  pending_request: { role_requests_id: string; roles_id: string; role_requests_created_at: string } | null;
  roles: LadderRole[];
}

type ClaimResult = { status: string; roles_id?: string; role_requests_id?: string };

export default function RolesPage() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData, __meta } = useUserData();
  const nav = useNav();
  nav.title(t('page_title_roles'));

  return (
    <Scaffold
      bodyClassName={theme === 'dark' ? styles.container_dark : styles.container_light}
      appBar={<div className={cols.appBar}><Header title={t('page_title_roles')} theme={theme} onBack={() => nav.pop()} position="static" /></div>}
    >
      <div className={styles.content}>
        {!__meta.isHydrated || !userData ? <PageLoading /> : <LadderBody />}
      </div>
    </Scaffold>
  );
}

function LadderBody() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData$ } = useUserData();

  const [ladder, demandLadder] = useDemandState<RoleLadder | null>(null, {
    key: 'role_ladder',
    persist: true,
    scope: 'secondary_flow',
    deps: [lang],
  });
  const [status, setStatus] = useState<'loading' | 'data' | 'error'>('loading');
  const [asking, setAsking] = useState<LadderRole | null>(null);
  const [busy, setBusy] = useState(false);
  const [outcome, setOutcome] = useState<{ title: string; message?: string } | null>(null);
  const confirmDialog = useDialog();
  const outcomeDialog = useDialog();

  const load = (override = false) => {
    if (!ladder) setStatus('loading');
    demandLadder(async ({ set }) => {
      try {
        const { data, error } = await supabaseBrowser.rpc('get_role_ladder', { p_locale: lang });
        if (error) throw error;
        const ladder = data as RoleLadder;
        ladder.roles = (ladder.roles ?? []).map(r => ({ ...r, roles_identity: displayRoleName(r.roles_identity, lang) }));
        set(ladder, override ? { override: true } : undefined);
        setStatus('data');
      } catch (e) {
        console.error('[roles] get_role_ladder error:', e);
        setStatus('error');
      }
    });
  };

  useEffect(() => {
    load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [lang]);

  useEffect(() => {
    if (ladder) setStatus('data');
  }, [ladder]);

  if (status === 'loading' && !ladder) return <PageLoading onRetry={() => load(true)} />;
  if (status === 'error' && !ladder)
    return <ErrorView text={t('error_occurred')} buttonText={t('reload_text')} onButtonClick={() => load(true)} />;
  if (!ladder) return null;

  const current = ladder.roles.find((r) => r.role_is_current);
  const pendingRole = ladder.pending_request ? ladder.roles.find((r) => r.roles_id === ladder.pending_request!.roles_id) : undefined;
  const byRoute = (route: RoleRoute) => ladder.roles.filter((r) => r.role_route === route);
  const base = byRoute('RoleRoute.signup');

  const ask = (role: LadderRole) => {
    setAsking(role);
    confirmDialog.open();
  };

  const claim = async () => {
    if (!asking) return;
    setBusy(true);
    try {
      if (!(await ensureSession())) return;
      const { data, error } = await supabaseBrowser.rpc('claim_role', { p_roles_id: asking.roles_id, p_locale: lang });
      if (error) throw error;
      const result = data as ClaimResult;
      confirmDialog.close();
      if (result.status === 'RoleClaim.granted') {
        // The role changed: refresh the signed-in user's record so every screen sees it.
        const { data: record, error: recordError } = await supabaseBrowser.rpc('get_user_record', { p_locale: lang });
        if (!recordError && record) userData$.set(new UserData(record));
        roleChanged();
        setOutcome({ title: t('roles_granted_title', { role: asking.roles_identity }), message: t('roles_granted_msg') });
      } else if (result.status === 'RoleClaim.requested' || result.status === 'RoleClaim.pending') {
        setOutcome({ title: t('roles_requested_title'), message: t('roles_requested_msg') });
      } else if (result.status === 'RoleClaim.not_eligible') {
        setOutcome({ title: t('roles_not_eligible_title'), message: t('roles_not_eligible_msg') });
      } else {
        setOutcome({ title: t('roles_not_eligible_title'), message: t('roles_unavailable_msg') });
      }
      outcomeDialog.open();
      load(true);
    } catch (e) {
      console.error('[roles] claim_role error:', e);
      confirmDialog.close();
      setOutcome({ title: t('error_occurred') });
      outcomeDialog.open();
    } finally {
      setBusy(false);
    }
  };

  const dialogLayout = {
    backgroundColor: theme === 'light' ? '#ffffff' : '#1c1c1c',
    titleColor: theme === 'light' ? '#111111' : '#ffffff',
    messageColor: theme === 'light' ? '#4a4a4a' : '#c4c4c4',
    // The page's accent (roles-page.module.css), not the package's default blue.
    primaryColor: theme === 'light' ? '#1c6b1e' : '#34d399',
    primaryTextColor: theme === 'light' ? '#ffffff' : '#0b1f17',
    margin: '16px',
    maxWidth: '420px',
  };

  return (
    <div className={styles.cols}>
      {/* Side: who you are and your record */}
      <aside className={styles.side}>
        <section className={styles.youCard} aria-labelledby="roles-you">
          <span className={styles.youLabel} id="roles-you">{t('roles_your_role')}</span>
          <span className={styles.youRole}>{current?.roles_identity ?? ''}</span>
          <span className={ladder.current_role_active ? styles.stateOn : styles.stateOff}>
            <StateIcon on={ladder.current_role_active} />
            {ladder.current_role_active ? t('roles_active') : t('roles_not_active')}
          </span>
          <p className={styles.youNote}>{t('roles_intro_sub')}</p>
        </section>

        <section className={styles.record} aria-labelledby="roles-record">
          <h2 className={styles.sectionTitle} id="roles-record">{t('roles_record_title')}</h2>
          <dl className={styles.recordGrid}>
            <Figure label={t('rule_answers_completed')} value={ladder.metrics.answers_completed ?? 0} />
            <Figure label={t('rule_answer_accuracy_pct')} value={`${ladder.metrics.answer_accuracy_pct ?? 0}%`} />
            <Figure label={t('rule_content_approved')} value={ladder.metrics.content_approved ?? 0} />
            <Figure label={t('rule_content_reviewed')} value={ladder.metrics.content_reviewed ?? 0} />
          </dl>
        </section>

        {pendingRole && (
          <div className={styles.pending} role="status">
            <ClockIcon />
            <span>{t('roles_pending_banner', { role: pendingRole.roles_identity })}</span>
          </div>
        )}
      </aside>

      {/* Main: the ladder */}
      <div className={styles.main}>
        <LadderSection
          title={t('roles_section_earn')}
          sub={t('roles_section_earn_sub')}
          roles={[...base, ...byRoute('RoleRoute.earn')]}
          ladder={ladder}
          onAsk={ask}
        />
        <LadderSection
          title={t('roles_section_verify')}
          sub={t('roles_section_verify_sub')}
          roles={byRoute('RoleRoute.verify')}
          ladder={ladder}
          onAsk={ask}
        />
        <LadderSection
          title={t('roles_section_invite')}
          sub={t('roles_section_invite_sub')}
          roles={byRoute('RoleRoute.invite')}
          ladder={ladder}
          onAsk={ask}
        />
      </div>

      <confirmDialog.DialogViewer
        title={asking ? (asking.role_route === 'RoleRoute.verify'
          ? t('roles_request_confirm_title', { role: asking.roles_identity })
          : t('roles_claim_confirm_title', { role: asking.roles_identity })) : ''}
        message={asking ? (asking.role_route === 'RoleRoute.verify'
          ? t('roles_request_confirm_msg')
          : t('roles_claim_confirm_msg', { current: current?.roles_identity ?? '' })) : ''}
        buttons={[
          {
            text: busy ? '' : (asking?.role_route === 'RoleRoute.verify' ? t('roles_request') : t('roles_claim')),
            variant: 'primary',
            loading: busy,
            onClick: claim,
          },
          { text: t('cancel_text'), variant: 'secondary', disabled: busy, onClick: () => confirmDialog.close() },
        ]}
        showCancel={false}
        closeOnBackdrop={!busy}
        layoutProp={dialogLayout}
        historyRoute="role-claim"
      />
      <outcomeDialog.DialogViewer
        title={outcome?.title ?? ''}
        message={outcome?.message}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => outcomeDialog.close() }]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={dialogLayout}
        historyRoute="role-claim-result"
      />
    </div>
  );
}

function LadderSection({ title, sub, roles, ladder, onAsk }: {
  title: string; sub: string; roles: LadderRole[]; ladder: RoleLadder; onAsk: (r: LadderRole) => void;
}) {
  if (roles.length === 0) return null;
  return (
    <section className={styles.section}>
      <div className={styles.sectionHead}>
        <h2 className={styles.sectionTitle}>{title}</h2>
        <p className={styles.sectionSub}>{sub}</p>
      </div>
      <ul className={styles.roleList}>
        {roles.map((r) => <RoleRow key={r.roles_id} role={r} ladder={ladder} onAsk={onAsk} />)}
      </ul>
    </section>
  );
}

function RoleRow({ role, ladder, onAsk }: { role: LadderRole; ladder: RoleLadder; onAsk: (r: LadderRole) => void }) {
  const { t } = useLanguage();
  const met = role.role_rules.filter((r) => r.met).length;
  const total = role.role_rules.length;
  const isPending = ladder.pending_request?.roles_id === role.roles_id;
  const isCurrent = role.role_is_current && ladder.current_role_active;

  let action: React.ReactNode;
  if (isCurrent) {
    action = <span className={styles.chipCurrent}><CheckIcon />{t('roles_current')}</span>;
  } else if (isPending) {
    action = <span className={styles.chipPending}><ClockIcon />{t('roles_pending')}</span>;
  } else if (role.role_eligible) {
    action = (
      <button type="button" className={styles.claimButton} onClick={() => onAsk(role)}>
        {role.role_route === 'RoleRoute.verify' ? t('roles_request') : t('roles_claim')}
      </button>
    );
  } else if (role.role_route === 'RoleRoute.invite') {
    action = <span className={styles.chipMuted}>{t('roles_invite_only')}</span>;
  } else if (role.role_route === 'RoleRoute.signup') {
    action = <span className={styles.chipMuted}>{t('roles_signup_base')}</span>;
  } else if (total > 0) {
    action = <span className={styles.chipMuted}>{t('roles_progress', { done: met, total })}</span>;
  } else {
    action = null;
  }

  return (
    <li className={`${styles.roleRow} ${isCurrent ? styles.roleRowCurrent : ''}`}>
      <div className={styles.roleTop}>
        <span className={styles.roleName}>{role.roles_identity}</span>
        <span className={styles.roleAction}>{action}</span>
      </div>
      {role.role_rules.length > 0 && !isCurrent && (
        <ul className={styles.rules}>
          {role.role_rules.map((rule) => <RuleLine key={rule.kind} rule={rule} />)}
        </ul>
      )}
      {role.role_route === 'RoleRoute.verify' && role.role_rules.length === 0 && !isCurrent && (
        <p className={styles.roleNote}>{t('roles_no_requirements')}</p>
      )}
    </li>
  );
}

function RuleLine({ rule }: { rule: RoleRule }) {
  const { t } = useLanguage();
  const pct = rule.target > 0 ? Math.min(100, Math.round((rule.current / rule.target) * 100)) : 100;
  const unit = rule.kind.endsWith('_pct') ? '%' : '';
  const label = t(`rule_${rule.kind}`);
  return (
    <li className={styles.rule}>
      <div className={styles.ruleText}>
        <span className={styles.ruleLabel}>
          {rule.met ? <CheckIcon /> : null}
          {label}
        </span>
        <span className={styles.ruleValue}>
          {rule.current}{unit} / {rule.target}{unit}
        </span>
      </div>
      <div className={styles.bar} role="progressbar" aria-valuemin={0} aria-valuemax={rule.target} aria-valuenow={rule.current} aria-label={label}>
        <span className={rule.met ? styles.barFillMet : styles.barFill} style={{ width: `${pct}%` }} />
      </div>
    </li>
  );
}

function Figure({ label, value }: { label: string; value: number | string }) {
  return (
    <div className={styles.figure}>
      <dt className={styles.figureLabel}>{label}</dt>
      <dd className={styles.figureValue}>{value}</dd>
    </div>
  );
}

// Solid icons, one set (ACADEMIX_PLAN Part VIII 5.2).
function CheckIcon() {
  return (
    <svg className={styles.icon} viewBox="0 0 24 24" aria-hidden="true">
      <path fill="currentColor" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm4.7 7.7-5.5 5.5a1 1 0 0 1-1.4 0l-2.5-2.5a1 1 0 1 1 1.4-1.4l1.8 1.8 4.8-4.8a1 1 0 1 1 1.4 1.4Z" />
    </svg>
  );
}
function ClockIcon() {
  return (
    <svg className={styles.icon} viewBox="0 0 24 24" aria-hidden="true">
      <path fill="currentColor" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm1 10.6 2.9 2.9a1 1 0 0 1-1.4 1.4l-3.2-3.2A1 1 0 0 1 11 13V7a1 1 0 1 1 2 0v5.6Z" />
    </svg>
  );
}
function StateIcon({ on }: { on: boolean }) {
  return on ? <CheckIcon /> : (
    <svg className={styles.icon} viewBox="0 0 24 24" aria-hidden="true">
      <path fill="currentColor" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm0 5a1 1 0 0 1 1 1v4a1 1 0 1 1-2 0V8a1 1 0 0 1 1-1Zm0 8.5a1.25 1.25 0 1 1 0 2.5 1.25 1.25 0 0 1 0-2.5Z" />
    </svg>
  );
}
