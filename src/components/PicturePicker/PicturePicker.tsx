'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { AddPhotoIcon, CloseIcon } from '@/components/Icons/Icons';
import { closest, cutFor, moved, PictureError, readPicture, shapePicture, uploadPicture, WHOLE, type Crop, type PictureProblem } from '@/lib/pictures';
import styles from './PicturePicker.module.css';

/**
 * The one way a person adds a picture (page standard, "Media"): choose or drop it, it shows at once in the shape people
 * will see, drag to move what is kept and pinch (or slide) to come closer, and it is saved behind that. Replace and remove sit on it.
 * `file`: one already chosen, taken as it opens. `width`: how wide it is kept.
 * `value` is the saved address; `onChange` hears it only once it is saved, and null when it is removed.
 */
export default function PicturePicker({ value, onChange, onBusy, ratio = 16 / 9, label, note, upload = uploadPicture, file, width }: {
  value: string | null; onChange: (url: string | null) => void; onBusy?: (busy: boolean) => void; ratio?: number; label: string; note?: string;
  upload?: (usersId: string, blob: Blob) => Promise<string>; file?: File | null; width?: number;
}) {
  const { t } = useLanguage();
  const { userData } = useUserData();
  const input = useRef<HTMLInputElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const picture = useRef<ImageBitmap | null>(null);
  const crop = useRef<Crop>(WHOLE);
  const turn = useRef(0);
  const [mine, setMine] = useState(false);          // the picture on screen is the one just chosen, not the saved one
  const [state, setState] = useState<'idle' | 'saving' | 'failed'>('idle');
  const [problem, setProblem] = useState<PictureProblem | null>(null);
  const [over, setOver] = useState(false);
  const [zoom, setZoom] = useState({ now: 1, most: 1 });
  const busy = useRef(onBusy); busy.current = onBusy;

  const draw = useCallback(() => {
    const p = picture.current, c = canvas.current;
    if (!p || !c) return;
    const cut = cutFor(p.width, p.height, ratio, crop.current);
    c.width = 1000; c.height = Math.round(1000 / ratio);
    c.getContext('2d')?.drawImage(p, cut.x, cut.y, cut.w, cut.h, 0, 0, c.width, c.height);
  }, [ratio]);
  useEffect(() => { if (mine) draw(); }, [mine, draw]);
  // Closed while one is still being saved: that save finishes and is told all the same (its picture is drawn before the first wait).
  useEffect(() => () => { picture.current?.close(); picture.current = null; }, []);

  const save = useCallback(async () => {
    const p = picture.current;
    if (!p || !userData?.usersId) return;
    const n = ++turn.current;                       // a newer choice wins over one still being saved
    setState('saving'); setProblem(null); busy.current?.(true);
    try {
      const url = await upload(userData.usersId, await shapePicture(p, ratio, crop.current, width));
      if (n !== turn.current) return;
      setState('idle'); onChange(url);
    } catch {
      if (n !== turn.current) return;
      setState('failed');
    }
    busy.current?.(false);
  }, [userData?.usersId, ratio, upload, onChange, width]);

  const take = async (file: File | null | undefined) => {
    if (!file) return;
    setProblem(null);
    try {
      const p = await readPicture(file);
      picture.current?.close();
      picture.current = p; crop.current = WHOLE; setZoom({ now: 1, most: closest(p.width, p.height, ratio) });
      setMine(true); draw(); void save();
    } catch (e) { setProblem(e instanceof PictureError ? e.problem : 'pic_not_picture'); }
  };
  const remove = () => {
    turn.current++; picture.current?.close(); picture.current = null;
    setMine(false); setState('idle'); setProblem(null); busy.current?.(false); onChange(null);
  };

  const given = useRef(file);
  useEffect(() => { const f = given.current; given.current = null; if (f) void take(f); }, []);   // eslint-disable-line react-hooks/exhaustive-deps

  // One finger (or the arrow keys) moves what is kept, two bring it closer; it is saved again when they lift.
  const fingers = useRef(new Map<number, { x: number; y: number }>()), touched = useRef(false);
  const change = (by: { x?: number; y?: number; zoom?: number }) => {
    const p = picture.current;
    if (!p) return;
    crop.current = moved(p.width, p.height, ratio, crop.current, by);
    touched.current = true; draw();
    if (by.zoom) setZoom((z) => ({ ...z, now: crop.current.zoom }));
  };
  const apart = () => { const [a, b] = [...fingers.current.values()]; return a && b ? Math.hypot(a.x - b.x, a.y - b.y) : 0; };
  const move = (e: React.PointerEvent) => {
    const was = fingers.current.get(e.pointerId), c = canvas.current;
    if (!was || !c) return;
    const before = apart(), box = c.getBoundingClientRect(), n = fingers.current.size;
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    change({ x: (e.clientX - was.x) / box.width / n, y: (e.clientY - was.y) / box.height / n, zoom: before ? crop.current.zoom * (apart() / before) : undefined });
  };
  const down = (e: React.PointerEvent) => { e.currentTarget.setPointerCapture(e.pointerId); fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY }); };
  const settle = () => { if (touched.current) { touched.current = false; void save(); } };
  const up = (e: React.PointerEvent) => { fingers.current.delete(e.pointerId); if (!fingers.current.size) settle(); };
  const nudge = (e: React.KeyboardEvent) => {
    const by = { ArrowLeft: { x: 0.1 }, ArrowUp: { y: 0.1 }, ArrowRight: { x: -0.1 }, ArrowDown: { y: -0.1 }, '+': { zoom: crop.current.zoom * 1.2 }, '-': { zoom: crop.current.zoom / 1.2 } }[e.key];
    if (!by || !picture.current) return;
    e.preventDefault(); change(by); settle();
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
        {mine && <canvas ref={canvas} className={styles.picture} role="img" tabIndex={0} aria-label={t('pic_yours')} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} onKeyDown={nudge} />}
        {!mine && value && <img className={styles.picture} src={value} alt={t('pic_yours')} />}
        {shown && (
          <div className={styles.tools}>
            <button type="button" onClick={open}>{t('pic_replace')}</button>
            <button type="button" className={styles.round} onClick={remove} aria-label={t('pic_remove')}><CloseIcon size={18} aria-hidden="true" /></button>
          </div>
        )}
        {state === 'saving' && <span className={styles.saving} aria-hidden="true" />}
      </div>
      {mine && zoom.most > 1.05 && (
        <label className={styles.zoom}><span aria-hidden="true">−</span><input type="range" min={1} max={zoom.most} step={0.01} value={zoom.now} aria-label={t('pic_zoom')} onChange={(e) => change({ zoom: Number(e.target.value) })} onPointerUp={settle} onKeyUp={settle} /><span aria-hidden="true">+</span></label>
      )}
      <p className={styles.line} role="status">
        {problem ? <span className={styles.bad}>{t(problem)}</span>
          : state === 'failed' ? <><span className={styles.bad}>{t('pic_failed')}</span> <button type="button" onClick={() => void save()}>{t('try_again')}</button></>
          : state === 'saving' ? t('pic_saving') : mine ? t('pic_move') : ''}
      </p>
    </div>
  );
}
