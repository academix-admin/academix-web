'use client';

import { useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import ErrorView from '@/components/ErrorView/ErrorView';
import { RefreshIcon } from '@/components/HeaderIcons/HeaderIcons';
import { BusinessIcon, CheckCircleIcon, ChevronDownIcon, EditNoteIcon, PersonAddIcon, PersonIcon, SchoolIcon, ShieldIcon, TrophyIcon, TranslateIcon } from '@/components/Icons/Icons';
import PageLoading from '@/components/Skeleton/PageLoading';
import { useLanguage } from '@/context/LanguageContext';
import { nextRole, ruleShare, WAYS, wayOf, type LadderRole, type RoleRule, type RoleWay } from '@/lib/roles/role-next';
import { useRoleLadder, type ClaimSaid } from '@/lib/stacks/roles-stack';
import cols from '@/styles/page-columns.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import SecurityFrame from '../security-shared/SecurityFrame';
import secure from '../security-shared/security.module.css';
import styles from './roles-page.module.css';

const ICONS: Record<string, typeof PersonIcon> = {
  student: SchoolIcon, teacher: SchoolIcon, creator: EditNoteIcon, academix_creator: EditNoteIcon, reviewer: CheckCircleIcon, academix_reviewer: CheckCircleIcon,
  translator: TranslateIcon, parent: PersonAddIcon, celebrity: TrophyIcon, organization: BusinessIcon, academic_institution: BusinessIcon, manager: ShieldIcon, administrator: ShieldIcon,
};
const RECORD = ['answers_completed', 'answer_accuracy_pct', 'content_approved', 'content_reviewed'];

/**
 * Roles (owner, 28 Dec 2026): the role they have and the one to go for next on the card, their record under it, then every role behind one
 * switch: earned, checked, invited. A role opens to show what it needs. Roles are earned, never bought; the server says who may ask and
 * `claim_role` checks again. The app's RolesScreen is the same.
 */
export default function RolesPage() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_roles'));
  const { ladder, failed, reload, claim } = useRoleLadder(lang);
  const [picked, setPicked] = useState<RoleWay | null>(null), [open, setOpen] = useState<string | null>(null);
  const [asking, setAsking] = useState<LadderRole | null>(null), [busy, setBusy] = useState(false);
  const [said, setSaid] = useState<{ what: ClaimSaid; role: string } | null>(null);
  const ask = useDialog();

  if (!ladder) return (
    <SecurityFrame title={t('page_title_roles')} onBack={() => nav.pop()} wide>
      {failed ? <ErrorView text={t('roles_load_failed')} buttonText={t('try_again')} onButtonClick={reload} /> : <PageLoading rows={5} card onRetry={reload} />}
    </SecurityFrame>
  );

  const now = ladder.roles.find((r) => r.role_is_current), next = nextRole(ladder.roles);
  const waiting = ladder.pending_request ? ladder.roles.find((r) => r.roles_id === ladder.pending_request?.roles_id) : undefined;
  const met = (r: LadderRole) => r.role_rules.filter((x) => x.met).length;
  const done = (r: LadderRole) => t('roles_progress', { done: met(r), total: r.role_rules.length });
  const way = picked ?? 'earn', shown = open ?? next?.roles_id;
  const start = (r: LadderRole) => { setSaid(null); setAsking(r); ask.open(); };
  const checked = asking?.role_route === 'RoleRoute.verify';

  const go = async () => {
    if (!asking || busy) return;
    setBusy(true);
    const what = await claim(asking);
    setBusy(false);
    ask.close();
    setSaid({ what, role: asking.roles_identity });
  };

  const state = (r: LadderRole) =>
    r.role_is_current ? t(ladder.current_role_active ? 'roles_current' : 'roles_not_active')
    : r === waiting ? t('roles_pending')
    : r.role_eligible ? t('roles_ready')
    : r.role_route === 'RoleRoute.signup' ? t('roles_signup_base')
    : r.role_route === 'RoleRoute.invite' ? '' : r.role_rules.length ? done(r) : t('roles_no_requirements');
  const news = said && { granted: t('roles_granted_title', { role: said.role }), requested: t('roles_requested_msg'), changed: t('roles_not_eligible_msg'), unavailable: t('roles_unavailable_msg'), failed: t('dev_failed') }[said.what];

  return (
    <SecurityFrame title={t('page_title_roles')} onBack={() => nav.pop()} wide actions={[{ icon: <RefreshIcon />, onClick: () => { setSaid(null); reload(); }, ariaLabel: t('refresh') }]}>
      <div className={cols.cols}>
        <div className={cols.lead}>
          <PictureCard place="roles">
            <div className={secure.lock}>
              <h2>{now?.roles_identity ?? ''}</h2>
              <p>{waiting ? t('roles_pending_banner', { role: waiting.roles_identity }) : next ? (next.role_eligible ? t('roles_next_ready', { role: next.roles_identity }) : t('roles_next', { role: next.roles_identity, done: met(next), total: next.role_rules.length })) : t('roles_intro_sub')}</p>
              <span>{t(ladder.current_role_active ? 'roles_active' : 'roles_not_active')}</span>
              {next?.role_eligible && !waiting && <button type="button" onClick={() => start(next)}>{t('roles_claim')}</button>}
            </div>
          </PictureCard>
          {news && <p className={said.what === 'granted' || said.what === 'requested' ? styles.good : styles.wrong} role="status">{news}</p>}
          <section aria-labelledby="roles-record">
            <h2 id="roles-record" className={styles.title}>{t('roles_record_title')}</h2>
            <dl className={styles.record}>
              {RECORD.map((k) => <div key={k}><dd>{(ladder.metrics?.[k] ?? 0).toLocaleString(lang)}{k.endsWith('_pct') ? '%' : ''}</dd><dt>{t(`rule_${k}`)}</dt></div>)}
            </dl>
          </section>
        </div>
        <section className={`${cols.rest} ${styles.rest}`}>
          <div className={styles.ways} role="tablist" aria-label={t('roles_ways')}>
            {WAYS.map((w) => <button key={w} type="button" role="tab" aria-selected={way === w} onClick={() => setPicked(w)}>{t(`roles_way_${w}`)}</button>)}
          </div>
          <p className={styles.note}>{t(`roles_section_${way}_sub`)}</p>
          <ul className={styles.list}>
            {ladder.roles.filter((r) => wayOf(r) === way).map((r) => {
              const Icon = ICONS[r.roles_checker.split('.').pop() ?? ''] ?? PersonIcon, may = r.role_eligible && !waiting;
              const more = !r.role_is_current && (r.role_rules.length > 0 || may), isOpen = more && shown === r.roles_id;
              const row = <><span className={styles.icon} aria-hidden="true"><Icon /></span><span className={styles.words}><b>{r.roles_identity}</b>{state(r) && <small data-on={r.role_is_current || may || undefined}>{state(r)}</small>}</span></>;
              return (
                <li key={r.roles_id}>
                  {more
                    ? <button type="button" className={styles.row} aria-expanded={isOpen} onClick={() => setOpen(isOpen ? '' : r.roles_id)}>{row}<ChevronDownIcon className={styles.turn} /></button>
                    : <div className={styles.row}>{row}</div>}
                  {isOpen && (
                    <div className={styles.needs}>
                      {r.role_rules.map((x) => <Need key={x.kind} rule={x} />)}
                      {may && <button type="button" className={styles.take} onClick={() => start(r)}>{t(r.role_route === 'RoleRoute.verify' ? 'roles_request' : 'roles_claim')}</button>}
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        </section>
      </div>
      <ask.DialogViewer
        historyRoute="role-claim"
        title={asking ? t(checked ? 'roles_request_confirm_title' : 'roles_claim_confirm_title', { role: asking.roles_identity }) : ''}
        message={checked ? t('roles_request_confirm_msg') : t('roles_claim_confirm_msg', { current: now?.roles_identity ?? '' })}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', disabled: busy, onClick: () => ask.close() },
          { text: t(checked ? 'roles_request' : 'roles_claim'), variant: 'primary', loading: busy, onClick: () => void go() },
        ]}
        showCancel={false} closeOnBackdrop={!busy}
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </SecurityFrame>
  );
}

function Need({ rule }: { rule: RoleRule }) {
  const { t, lang } = useLanguage();
  const unit = rule.kind.endsWith('_pct') ? '%' : '', label = t(`rule_${rule.kind}`), n = (x: number) => `${x.toLocaleString(lang)}${unit}`;
  return (
    <div className={styles.need} data-met={rule.met || undefined}>
      <span>{label}{rule.met && <CheckCircleIcon />}</span><b>{t('roles_of', { now: n(rule.current), all: n(rule.target) })}</b>
      <i role="progressbar" aria-label={label} aria-valuemin={0} aria-valuemax={rule.target} aria-valuenow={Math.min(rule.current, rule.target)}><i style={{ width: `${ruleShare(rule) * 100}%` }} /></i>
    </div>
  );
}
