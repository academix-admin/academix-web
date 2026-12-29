'use client';

import { useEffect, useRef, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { RefreshIcon } from '@/components/HeaderIcons/HeaderIcons';
import { ComputerIcon, PhoneIcon } from '@/components/Icons/Icons';
import ErrorView from '@/components/ErrorView/ErrorView';
import PageLoading from '@/components/Skeleton/PageLoading';
import { useLanguage } from '@/context/LanguageContext';
import { ago } from '@/lib/ago';
import { deviceKind, deviceName } from '@/lib/devices/device-words';
import { useDeviceSessions, type Device } from '@/lib/stacks/device-sessions-stack';
import cols from '@/styles/page-columns.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import SecurityFrame from '../security-shared/SecurityFrame';
import secure from '../security-shared/security.module.css';
import styles from './device-sessions.module.css';

/**
 * Where the account is open (owner, 28 Dec 2026): this device on the card with how many others there are and the one button that ends them
 * all, then the others, newest first, 20 at a time. A log-out shows at once. The app's DeviceSessionsScreen is the same.
 */
export default function DeviceSessions() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_device_sessions'));
  const { state, reload, more, endOne, endUnused, endOthers } = useDeviceSessions();
  const { here, others, total, unused, places } = state;
  const elsewhere = Math.max(0, total - (here ? 1 : 0));
  const [wrong, setWrong] = useState(false), [moreFailed, setMoreFailed] = useState(false);
  const ask = useDialog(), [asking, setAsking] = useState<'all' | 'unused' | Device>('all');
  const askFirst = (what: typeof asking) => { setAsking(what); ask.open(); };

  const act = async (what: Promise<boolean>) => { setWrong(false); setWrong(!(await what)); };
  const next = useRef(async () => {});
  next.current = async () => setMoreFailed(!(await more()));

  const end = useRef<HTMLDivElement | null>(null);
  useEffect(() => {
    const el = end.current;
    if (!el) return;
    const io = new IntersectionObserver((seen) => { if (seen.some((e) => e.isIntersecting)) void next.current(); }, { rootMargin: '300px' });
    io.observe(el);
    return () => io.disconnect();
  });

  const name = (d: Device) => deviceName(d, t('dev_unknown'));
  const placeOf = (d: Device) => { const p = d.ip ? places[d.ip] : undefined; return p ? [p.city, p.country].filter(Boolean).join(', ') : ''; };
  const count = (key: string, n: number) => t(n === 1 ? `${key}_one` : key, { n: n.toLocaleString(lang) });

  if (!others) return (
    <SecurityFrame title={t('devices_sessions')} onBack={() => nav.pop()} wide>
      {state.failed ? <ErrorView text={t('dev_load_failed')} buttonText={t('try_again')} onButtonClick={() => void reload()} /> : <PageLoading rows={5} card onRetry={() => void reload()} />}
    </SecurityFrame>
  );
  return (
    <SecurityFrame title={t('devices_sessions')} onBack={() => nav.pop()} wide actions={[{ icon: <RefreshIcon />, onClick: () => { setWrong(false); void reload(); }, ariaLabel: t('refresh') }]}>
      <div className={cols.cols}>
        <div className={cols.lead}>
          <PictureCard scene="tech" live>
            <div className={secure.lock}>
              <h2>{here ? name(here) : t('this_device')}</h2>
              <p>{here && placeOf(here) ? t('dev_this_place', { place: placeOf(here) }) : t('this_device')}</p>
              <span role="status">{elsewhere ? count('dev_also_open', elsewhere) : t('sec_open_here')}</span>
              {elsewhere > 0 && <button type="button" onClick={() => askFirst('all')}>{t('dev_end_others')}</button>}
            </div>
          </PictureCard>
        </div>
        <section className={`${cols.rest} ${styles.rest}`} aria-labelledby="dev-others">
          <div className={styles.head}><h2 id="dev-others">{t('dev_others')}</h2><p>{t(others.length || elsewhere ? 'dev_others_note' : 'dev_none')}</p></div>
          {(wrong || state.failed) && <p className={styles.wrong} role="alert">{t('dev_failed')}</p>}
          {unused > 0 && (
            <div className={styles.unused}><b>{count('dev_unused', unused)}</b><button type="button" onClick={() => askFirst('unused')}>{t(unused === 1 ? 'dev_end_unused_one' : 'dev_end_unused')}</button></div>
          )}
          {others.length > 0 && (
            <ul className={styles.list}>
              {others.map((d) => (
                <li key={d.id}>
                  <span className={styles.icon} aria-hidden="true">{deviceKind(d) === 'phone' ? <PhoneIcon /> : <ComputerIcon />}</span>
                  <div><b>{name(d)}</b><span>{[placeOf(d), ago(d.used_at, lang)].filter(Boolean).join(', ')}</span></div>
                  <button type="button" aria-label={t('dev_end_label', { device: name(d) })} onClick={() => askFirst(d)}>{t('log_out')}</button>
                </li>
              ))}
            </ul>
          )}
          {state.more && (moreFailed
            ? <button type="button" className={styles.again} onClick={() => void next.current()}>{t('dev_more_failed')}</button>
            : <div ref={end} className={styles.end} role="status" aria-label={t('loading')}><i aria-hidden="true" /></div>)}
        </section>
      </div>
      <ask.DialogViewer
        historyRoute="devices-end-others"
        title={asking === 'all' ? t('dev_end_others_ask') : asking === 'unused' ? t('dev_end_unused_ask') : t('dev_end_one_ask', { device: name(asking) })}
        message={asking === 'all' || asking === 'unused' ? count('dev_end_others_note', asking === 'all' ? elsewhere : unused) : t('dev_end_one_note')}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', onClick: () => ask.close() },
          { text: t(asking === 'all' ? 'dev_end_others' : 'log_out'), variant: 'danger', onClick: () => { ask.close(); void act(asking === 'all' ? endOthers() : asking === 'unused' ? endUnused() : endOne(asking)); } },
        ]}
        showCancel={false} closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </SecurityFrame>
  );
}
