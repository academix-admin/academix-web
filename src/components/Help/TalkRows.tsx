'use client';

import { Avatar } from '@academix-admin/avatar';
import { useLanguage } from '@/context/LanguageContext';
import type { TalkRow } from '@/lib/help/help-rules';
import { momentWords } from '@/utils/moment-words';
import KindTile from './KindTile';
import styles from './Help.module.css';

/** My messages: who spoke last and what they said. */
export default function TalkRows({ rows, onOpen }: { rows: TalkRow[]; onOpen: (r: TalkRow) => void }) {
  const { t, lang } = useLanguage();
  return (
    <ul className={styles.rows}>
      {rows.map((r) => (
        <li key={r.id}>
          <button type="button" className={styles.row} onClick={() => onOpen(r)}>
            {r.last?.team ? <Avatar src={r.last.image} name={r.last.name} size={40} alt="" /> : <KindTile kind={r.kind} />}
            <span className={styles.talkRow} data-new={r.new}>
              <b><span>{r.last?.team ? r.last.name : t(`hc_${r.kind}`)}</span><small>{momentWords(r.at, lang)}</small></b>
              <p>{!r.last ? '' : r.last.body ? `${r.last.team ? '' : `${t('hc_you')}: `}${r.last.body}` : t('hc_a_picture')}</p>
            </span>
            {r.new ? <i className={styles.dot} role="img" aria-label={t('nt_new')} /> : r.state === 'done' && <span className={styles.state}>{t('hc_settled')}</span>}
          </button>
        </li>
      ))}
    </ul>
  );
}
