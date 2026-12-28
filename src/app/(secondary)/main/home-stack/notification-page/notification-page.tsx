'use client';

import { useEffect, useMemo, useRef } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { markNoticesRead, useNotices, useUnread } from '@/lib/stacks/notices-stack';
import { useReminder } from '@/lib/stacks/reminder-stack';
import { noticeDays, noticeView, type Notice, type NoticeIcon } from '@/lib/notices/notice-rules';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import styles from './notification-page.module.css';

/**
 * Notifications (ACADEMIX_PLAN Part X, row 4): what happened while you were away, under day headings, each opening
 * the page it is about. Seeing the page reads it; what was new when it opened keeps its dot until you leave.
 */
const PATHS: Record<NoticeIcon, string> = {
  cup: 'M7 3h10v2h3v3a4 4 0 0 1-4.2 4A5 5 0 0 1 13 14.9V18h3v3H8v-3h3v-3.1A5 5 0 0 1 8.2 12 4 4 0 0 1 4 8V5h3V3Zm0 4H6v1c0 .9.5 1.6 1.2 1.9A5 5 0 0 1 7 9V7Zm10 0v2c0 .3 0 .6-.2.9.7-.3 1.2-1 1.2-1.9V7h-1Z',
  game: 'M5 4h14a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1Zm3 4v2h8V8H8Zm0 4v2h5v-2H8Z',
  back: 'M10 5 4 11l6 6v-4h4a4 4 0 0 1 4 4v1h2v-1a6 6 0 0 0-6-6h-4V5Z',
  in: 'M11 4h2v8.2l3.3-3.3 1.4 1.4L12 16l-5.7-5.7 1.4-1.4 3.3 3.3V4ZM5 18h14v2H5v-2Z',
  out: 'M12 4l5.7 5.7-1.4 1.4L13 7.8V16h-2V7.8l-3.3 3.3-1.4-1.4L12 4ZM5 18h14v2H5v-2Z',
  warn: 'M12 3 2 20h20L12 3Zm-1 6h2v5h-2V9Zm0 6.5h2v2h-2v-2Z',
  credit: 'M3 7a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v3a2 2 0 0 0 0 4v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-3a2 2 0 0 0 0-4V7Zm10 1v2h2V8h-2Zm0 3v2h2v-2h-2Zm0 3v2h2v-2h-2Z',
  person: 'M12 12a4.5 4.5 0 1 0 0-9 4.5 4.5 0 0 0 0 9Zm-8 9c0-4 3.6-7 8-7s8 3 8 7H4Z',
  seal: 'M23 12l-2.44-2.78.34-3.68-3.61-.82-1.89-3.18L12 3 8.6 1.54 6.71 4.72l-3.61.81.34 3.68L1 12l2.44 2.78-.34 3.69 3.61.82 1.89 3.18L12 21l3.4 1.46 1.89-3.18 3.61-.82-.34-3.68L23 12zm-13 5l-4-4 1.41-1.41L10 14.17l6.59-6.59L18 9l-8 8z',
  shield: 'M12 1L3 5v6c0 5.55 3.84 10.74 9 12 5.16-1.26 9-6.45 9-12V5l-9-4zm-2 16l-4-4 1.41-1.41L10 14.17l6.59-6.59L18 9l-8 8z',
  message: 'M4 3h16a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2h-8l-5 4v-4H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2Zm3 5v2h10V8H7Zm0 4v2h7v-2H7Z',
  clock: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18Zm-1 4h2v4.6l3.2 1.9-1 1.7L11 12.7V7Z',
};

export default function NotificationPage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('page_title_notifications'));
  const { notices, more, load, reload, retry, loadMore } = useNotices(lang);
  const { set: setUnread } = useUnread();
  const { reminder, load: loadReminder, toggle, saving, failed } = useReminder(lang);

  // Every visit reads again; what is already here stays on screen meanwhile.
  const opened = useRef(false);
  useEffect(() => { if (userData && !opened.current) { opened.current = true; reload(); loadReminder(); } }, [userData, reload, loadReminder]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);
  useEffect(() => { if (userData) load(); }, [userData, load, lang]);

  const newest = notices.items[0];
  useEffect(() => {
    if (!newest || newest.read) return;
    void markNoticesRead(newest.at).then((left) => { if (left !== null) setUnread(left); });
  }, [newest, setUnread]);

  const days = useMemo(() => noticeDays(notices.items.filter((n) => noticeView(n, lang)), lang, { today: t('nt_today'), yesterday: t('nt_yesterday') }), [notices.items, lang, t]);

  // The next page is read when its end comes into view.
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = end.current;
    if (!el || !notices.next || more === 'failed') return;
    const io = new IntersectionObserver(([e]) => { if (e.isIntersecting) void loadMore(); });
    io.observe(el);
    return () => io.disconnect();
  }, [notices.next, more, loadMore]);

  const open = (n: Notice) => {
    const to = noticeView(n, lang)?.to;
    if (to === 'friends') void nav.goToGroupId('rewards-stack', { section: 'friends' });
    else if (to === 'quiz') void nav.goToGroupId('quiz-stack');
    else if (to) void nav.push(to.page, to.params);
  };

  const row = (n: Notice) => {
    const v = noticeView(n, lang)!;
    const inside = (
      <>
        <span className={styles.icon} data-tone={v.icon === 'warn' ? 'warn' : undefined}><svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path fillRule="evenodd" d={PATHS[v.icon]} /></svg></span>
        <span className={styles.words}>
          <span className={styles.title}>{t(v.title, v.titleArgs)}</span>
          {v.body && <span className={styles.body}>{t(v.body, v.bodyArgs)}</span>}
        </span>
        <span className={styles.end}>
          <time className={styles.time} dateTime={n.at}>{new Date(n.at).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' })}</time>
          {!n.read && <span className={styles.dot} role="img" aria-label={t('nt_new')} />}
        </span>
      </>
    );
    return <li key={n.id}>{v.to ? <button type="button" className={styles.row} onClick={() => open(n)}>{inside}</button> : <div className={styles.row}>{inside}</div>}</li>;
  };

  return (
    <Scaffold appBar={<Header title={t('notification_text')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {reminder !== 'hidden' && (
          <label className={styles.remind}>
            <span className={styles.words}>
              <span className={styles.title}>{t('rm_title')}</span>
              <span className={styles.body} role="status">{t(failed ? 'rm_failed' : reminder === 'blocked' ? 'rm_blocked' : reminder === 'on' ? 'rm_on_body' : 'rm_off_body')}</span>
            </span>
            <input type="checkbox" role="switch" className={styles.switch} checked={reminder === 'on'} disabled={saving || reminder === 'blocked'} onChange={() => void toggle()} />
          </label>
        )}
        {notices.status === 'loading' && <ul className={styles.list} aria-hidden="true">{[0, 1, 2, 3].map((i) => <li key={i} className={styles.ghost}><span /><span /></li>)}</ul>}
        {notices.status === 'error' && <ErrorView text={t('nt_failed')} buttonText={t('try_again')} onButtonClick={retry} />}
        {notices.status === 'ready' && days.length === 0 && <NoResultsView text={t('nt_empty_body')} />}
        {days.map((d) => (
          <section key={d.day} className={styles.section} aria-label={d.day}>
            <h2 className={styles.day}>{d.day}</h2>
            <ul className={styles.list}>{d.items.map(row)}</ul>
          </section>
        ))}
        <div ref={end} />
        {more === 'failed' && <button type="button" className={styles.more} onClick={() => void loadMore()}>{t('nt_more_failed')}. {t('try_again')}</button>}
      </div>
    </Scaffold>
  );
}
