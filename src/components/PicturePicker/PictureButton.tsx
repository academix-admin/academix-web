'use client';

import { useCallback, useRef, useState } from 'react';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import DialogCancel from '@/components/DialogCancel';
import { useLanguage } from '@/context/LanguageContext';
import { AddPhotoIcon } from '@/components/Icons/Icons';
import PicturePicker from './PicturePicker';
import styles from './PicturePicker.module.css';

/**
 * A small picture that belongs to one line of text (an answer), inside its field. A tap chooses one and opens it in the shape players will
 * see, to move and bring closer; a tap on one already there opens it again, to replace or remove.
 */
export default function PictureButton({ value, onChange, onBusy, label }: { value: string; onChange: (url: string) => void; onBusy?: (by: 1 | -1) => void; label: string }) {
  const { t } = useLanguage();
  const input = useRef<HTMLInputElement>(null), saving = useRef(false);
  const [file, setFile] = useState<File | null>(null), [busy, setBusy] = useState(false);
  const [id, sheet, open] = useBottomController();
  const say = useCallback((on: boolean) => { if (on === saving.current) return; saving.current = on; setBusy(on); onBusy?.(on ? 1 : -1); }, [onBusy]);
  return (
    <>
      <input ref={input} type="file" accept="image/*" hidden onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ''; if (f) { setFile(f); sheet.open(); } }} />
      <button type="button" className={styles.small} aria-busy={busy} aria-label={`${label}: ${t(value ? 'pic_yours' : 'pic_add')}`}
        onMouseDown={(e) => e.preventDefault()} onClick={() => { if (!value) return input.current?.click(); setFile(null); sheet.open(); }}>
        {value ? <img src={value} alt="" /> : <AddPhotoIcon size={22} aria-hidden="true" />}
      </button>
      <BottomViewer historyRoute={`picture:${id}`} id={id} isOpen={open} onClose={sheet.close} ariaLabel={label} closeThreshold={0.2} zIndex={1000}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }} layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '520px' }}>
        <div className={styles.sheet}>
          <h2>{label}</h2>
          <PicturePicker value={value || null} onChange={(url) => onChange(url ?? '')} onBusy={say} label={t('pic_add')} ratio={4 / 3} width={800} file={file} />
          <button type="button" className={styles.done} onClick={sheet.close}>{t('steps_done')}</button>
        </div>
      </BottomViewer>
    </>
  );
}
