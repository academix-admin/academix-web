'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { AddPhotoIcon, CloseIcon } from '@/components/Icons/Icons';
import { cutFor, PictureError, readPicture, shapePicture, uploadPicture, type PictureProblem } from '@/lib/pictures';
import styles from './PicturePicker.module.css';

/**
 * The one way a person adds a picture (page standard, "Media"): choose or drop it, it shows at once in the shape people
 * will see, drag to move what is kept, and it is saved behind that. Replace and remove sit on the picture.
 * `value` is the saved address; `onChange` hears it only once it is saved, and null when it is removed.
 */
export default function PicturePicker({ value, onChange, onBusy, ratio = 16 / 9, label, note, upload = uploadPicture }: {
  value: string | null; onChange: (url: string | null) => void; onBusy?: (busy: boolean) => void; ratio?: number; label: string; note?: string;
  upload?: (usersId: string, blob: Blob) => Promise<string>;
}) {
  const { t } = useLanguage();
  const { userData } = useUserData();
  const input = useRef<HTMLInputElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const picture = useRef<ImageBitmap | null>(null);
  const focus = useRef(0.5);
  const turn = useRef(0);
  const [mine, setMine] = useState(false);          // the picture on screen is the one just chosen, not the saved one
  const [state, setState] = useState<'idle' | 'saving' | 'failed'>('idle');
  const [problem, setProblem] = useState<PictureProblem | null>(null);
  const [over, setOver] = useState(false);
  const busy = useRef(onBusy); busy.current = onBusy;

  const draw = useCallback(() => {
    const p = picture.current, c = canvas.current;
    if (!p || !c) return;
    const cut = cutFor(p.width, p.height, ratio, focus.current);
    c.width = 1000; c.height = Math.round(1000 / ratio);
    c.getContext('2d')?.drawImage(p, cut.x, cut.y, cut.w, cut.h, 0, 0, c.width, c.height);
  }, [ratio]);
  useEffect(() => { if (mine) draw(); }, [mine, draw]);
  useEffect(() => () => { turn.current++; picture.current?.close(); }, []);

  const save = useCallback(async () => {
    const p = picture.current;
    if (!p || !userData?.usersId) return;
    const n = ++turn.current;                       // a newer choice wins over one still being saved
    setState('saving'); setProblem(null); busy.current?.(true);
    try {
      const url = await upload(userData.usersId, await shapePicture(p, ratio, focus.current));
      if (n !== turn.current) return;
      setState('idle'); onChange(url);
    } catch {
      if (n !== turn.current) return;
      setState('failed');
    }
    busy.current?.(false);
  }, [userData?.usersId, ratio, upload, onChange]);

  const take = async (file: File | null | undefined) => {
    if (!file) return;
    setProblem(null);
    try {
      const p = await readPicture(file);
      picture.current?.close();
      picture.current = p; focus.current = 0.5;
      setMine(true); draw(); void save();
    } catch (e) { setProblem(e instanceof PictureError ? e.problem : 'pic_not_picture'); }
  };
  const remove = () => {
    turn.current++; picture.current?.close(); picture.current = null;
    setMine(false); setState('idle'); setProblem(null); busy.current?.(false); onChange(null);
  };

  // Drag (or the arrow keys) moves which part is kept; it is saved again when the finger lifts.
  const drag = useRef<{ at: number; focus: number; moved: boolean } | null>(null);
  const move = (e: React.PointerEvent) => {
    const d = drag.current, p = picture.current, c = canvas.current;
    if (!d || !p || !c) return;
    const box = c.getBoundingClientRect(), wide = p.width / p.height > ratio;
    const cut = cutFor(p.width, p.height, ratio), spare = wide ? p.width - cut.w : p.height - cut.h;
    if (spare < 1) return;
    const step = ((wide ? e.clientX : e.clientY) - d.at) / (wide ? box.width / cut.w : box.height / cut.h) / spare;
    focus.current = Math.min(1, Math.max(0, d.focus - step));
    d.moved = true; draw();
  };
  const down = (e: React.PointerEvent) => {
    const p = picture.current;
    if (!p) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    drag.current = { at: p.width / p.height > ratio ? e.clientX : e.clientY, focus: focus.current, moved: false };
  };
  const up = () => { if (drag.current?.moved) void save(); drag.current = null; };
  const nudge = (e: React.KeyboardEvent) => {
    const by = { ArrowLeft: -0.1, ArrowUp: -0.1, ArrowRight: 0.1, ArrowDown: 0.1 }[e.key];
    if (!by || !picture.current) return;
    e.preventDefault(); focus.current = Math.min(1, Math.max(0, focus.current + by)); draw(); void save();
  };

  const shown = mine || !!value;
  const open = () => input.current?.click();
  return (
    <div className={styles.root}>
      <input ref={input} type="file" accept="image/*" hidden onChange={(e) => { void take(e.target.files?.[0]); e.target.value = ''; }} />
      <div className={`${styles.frame} ${over ? styles.over : ''}`} style={{ aspectRatio: String(ratio) }}
        onDragOver={(e) => { e.preventDefault(); setOver(true); }} onDragLeave={() => setOver(false)}
        onDrop={(e) => { e.preventDefault(); setOver(false); void take(e.dataTransfer.files?.[0]); }}>
        {!shown && (
          <button type="button" className={styles.empty} onClick={open}>
            <span className={styles.badge}><AddPhotoIcon size={28} aria-hidden="true" /></span>
            <b>{label}</b>
            {note && <span>{note}</span>}
          </button>
        )}
        {mine && <canvas ref={canvas} className={styles.picture} role="img" tabIndex={0} style={{ touchAction: picture.current && picture.current.width / picture.current.height > ratio ? 'pan-y' : 'none' }} aria-label={t('pic_yours')} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onKeyDown={nudge} />}
        {!mine && value && <img className={styles.picture} src={value} alt={t('pic_yours')} />}
        {shown && (
          <div className={styles.tools}>
            <button type="button" onClick={open}>{t('pic_replace')}</button>
            <button type="button" className={styles.round} onClick={remove} aria-label={t('pic_remove')}><CloseIcon size={18} aria-hidden="true" /></button>
          </div>
        )}
        {state === 'saving' && <span className={styles.saving} aria-hidden="true" />}
      </div>
      <p className={styles.line} role="status">
        {problem ? <span className={styles.bad}>{t(problem)}</span>
          : state === 'failed' ? <><span className={styles.bad}>{t('pic_failed')}</span> <button type="button" onClick={() => void save()}>{t('try_again')}</button></>
          : state === 'saving' ? t('pic_saving') : mine ? t('pic_move') : ''}
      </p>
    </div>
  );
}
