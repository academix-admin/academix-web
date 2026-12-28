'use client';

import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { AddPhotoIcon, CloseIcon, SendIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { PictureError } from '@/lib/pictures';
import { sendPicture } from '@/lib/help/help-service';
import { helpWords, MAX } from '@/lib/help/help-rules';
import styles from './Help.module.css';

/**
 * One box with everything inside it: the words, a picture (a receipt, a screenshot) and Send; `small` is the chat's, one line that floats over the talk. `onSend` answers null when it went (the box
 * empties), otherwise the server's word for why not (what was written stays).
 */
export default function WriteBox({ label, hint, small = false, min = 1, usersId, note = false, tools, value, onText, onSend }: {
  label: string; hint: string; small?: boolean; min?: number; /** Null: a visitor, who sends no pictures. */ usersId: string | null; note?: boolean; tools?: ReactNode;
  value?: string; onText?: (text: string) => void; onSend: (body: string, picture: string | null) => Promise<string | null>;
}) {
  const { t } = useLanguage();
  const [text, setText] = useState(value ?? ''), [busy, setBusy] = useState(false), [problem, setProblem] = useState<string | null>(null);
  const [picture, setPicture] = useState<{ name: string | null; show: string } | null>(null);
  const id = useId(), file = useRef<HTMLInputElement>(null), area = useRef<HTMLTextAreaElement>(null), keys = useRef(false);
  useEffect(() => { keys.current = window.matchMedia('(hover: hover) and (pointer: fine)').matches; }, []);
  useEffect(() => () => { if (picture) URL.revokeObjectURL(picture.show); }, [picture]);
  const ready = (text.trim().length > 0 || !!picture?.name) && !(picture && !picture.name) && !busy;
  const say = (x: string) => { setText(x); onText?.(x); setProblem(null); };
  const add = async (f: File | undefined) => {
    if (!f || !usersId) return;
    setProblem(null); setPicture({ name: null, show: URL.createObjectURL(f) });
    try { const name = await sendPicture(usersId, f); setPicture((p) => p && { name, show: p.show }); } catch (e) { setPicture(null); setProblem(t(e instanceof PictureError ? e.problem : 'pic_failed')); }
  };
  const go = async () => {
    if (!ready) return;
    if (!picture && text.trim().length < min) { setProblem(t('hc_short')); return; }
    setBusy(true); setProblem(null);
    const why = await onSend(text.trim(), picture?.name ?? null);
    setBusy(false);
    if (why) setProblem(t(helpWords(why))); else { say(''); setPicture(null); area.current?.focus(); }
  };
  const photo = usersId && <><input ref={file} type="file" accept="image/*" hidden onChange={(e) => { void add(e.target.files?.[0]); e.target.value = ''; }} /><button type="button" className={styles.icon} aria-label={t('pic_add')} disabled={!!picture} onClick={() => file.current?.click()}><AddPhotoIcon size={24} /></button></>;
  const count = text.length > MAX - 200 && <span className={styles.count}>{text.length} / {MAX}</span>;
  // The box keeps the keyboard: a tap on Send must not close it first.
  const button = { type: 'button' as const, disabled: !ready, 'aria-busy': busy, onMouseDown: (e: React.MouseEvent) => e.preventDefault(), onClick: () => void go() };
  const wrong = problem && <p id={`${id}-p`} className={styles.problem} role="alert">{problem}</p>;
  return (
    <>
      {small && tools && <div className={styles.over}>{tools}</div>}
      {small && wrong}
      <div className={styles.field} data-small={small} data-note={note}>
        {picture && <span className={styles.attached} aria-busy={!picture.name}><img src={picture.show} alt={t('hc_a_picture')} style={{ opacity: picture.name ? 1 : 0.5 }} /><button type="button" aria-label={t('pic_remove')} onClick={() => setPicture(null)}><CloseIcon size={18} /></button></span>}
        {small && photo}
        <textarea ref={area} aria-label={label} placeholder={hint} value={text} maxLength={MAX} rows={small ? 1 : 4} aria-invalid={!!problem} aria-describedby={problem ? `${id}-p` : undefined} onChange={(e) => say(e.target.value)}
          onKeyDown={(e) => { if (small && keys.current && e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) { e.preventDefault(); void go(); } }} />
        {small ? <>{count}<button {...button} className={styles.round} aria-label={t('hc_send')}><SendIcon size={22} /></button></>
          : <div className={styles.foot}>{photo}{tools}{count}<button {...button} className={styles.send}>{t(busy ? 'ra_sending' : 'hc_send')}</button></div>}
      </div>
      {!small && wrong}
    </>
  );
}
