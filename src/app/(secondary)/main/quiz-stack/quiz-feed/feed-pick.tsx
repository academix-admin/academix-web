'use client';

import { useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { useToast } from '@academix-admin/toast';
import FeedScene from '@/components/FeedScene/FeedScene';
import { CheckIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import { PICK_MIN, type FeedTopic } from '@/lib/feed/feed-rules';
import styles from './quiz-feed.module.css';

/** What do you like? Asked once, before the first card; changed any time from "Why". */
export default function FeedPick({ topics, first, onSave, onCancel, onGames }: { topics: FeedTopic[]; first: boolean; onSave: (keys: string[]) => Promise<boolean>; onCancel: () => void; onGames: () => void }) {
  const { t } = useLanguage();
  const toast = useToast();
  const [picked, setPicked] = useState(() => new Set(topics.filter((x) => x.picked).map((x) => x.key)));
  const [busy, setBusy] = useState(false);
  const left = PICK_MIN - picked.size;
  const turn = (key: string) => setPicked((p) => { const n = new Set(p); if (n.has(key)) n.delete(key); else n.add(key); return n; });
  const save = async () => {
    setBusy(true);
    const ok = await onSave([...picked]);
    setBusy(false);
    if (!ok) toast.show({ id: 'fd-pick', tone: 'error', message: t('fd_not_saved') });
  };
  return (
    <div className={styles.pick}>
      <div className={styles.pickScroll}>
        <header>
          <h1>{t('fd_pick_title')}</h1>
          <p>{t('fd_pick_body')}</p>
        </header>
        <div className={styles.tiles}>
          {topics.map((x) => (
            <button key={x.key} type="button" className={styles.tile} aria-pressed={picked.has(x.key)} onClick={() => turn(x.key)}>
              <FeedScene scene={x.key} still />
              <span>{x.name}</span>
              <em aria-hidden="true"><CheckIcon size={18} /></em>
            </button>
          ))}
        </div>
      </div>
      <div className={styles.pickFoot}>
        <button type="button" className={actions.primary} disabled={left > 0 || busy} onClick={() => void save()}>
          {busy ? <span className={actions.spinner} aria-label={t('loading')} /> : left > 0 ? t(left === 1 ? 'fd_pick_one' : 'fd_pick_more', { n: String(left) }) : t(first ? 'fd_start' : 'fd_save_likes')}
        </button>
        <button type="button" className={actions.link} onClick={first ? onGames : onCancel}>{t(first ? 'fd_just_games' : 'cancel_text')}</button>
      </div>
    </div>
  );
}
