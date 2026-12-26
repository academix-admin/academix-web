'use client';

import { useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { AddPhotoIcon, CloseIcon } from '@/components/Icons/Icons';
import { PictureError, readPicture, shapePicture, uploadPicture } from '@/lib/pictures';
import styles from './PicturePicker.module.css';

/** A small picture that belongs to one line of text (an answer), inside its field: a tap adds it, a tap on it takes it off. */
export default function PictureButton({ value, onChange, onProblem, onBusy, label }: {
  value: string; onChange: (url: string) => void; onProblem: (key: string | null) => void; onBusy?: (by: 1 | -1) => void; label: string;
}) {
  const { t } = useLanguage();
  const { userData } = useUserData();
  const input = useRef<HTMLInputElement>(null);
  const [saving, setSaving] = useState(false);
  const take = async (file: File | undefined) => {
    if (!file || !userData?.usersId) return;
    onProblem(null); setSaving(true); onBusy?.(1);
    try {
      const p = await readPicture(file);
      try { onChange(await uploadPicture(userData.usersId, await shapePicture(p, 4 / 3, 0.5, 800))); } finally { p.close(); }
    } catch (e) { onProblem(e instanceof PictureError ? e.problem : 'pic_failed'); }
    setSaving(false); onBusy?.(-1);
  };
  return (
    <>
      <input ref={input} type="file" accept="image/*" hidden onChange={(e) => { void take(e.target.files?.[0]); e.target.value = ''; }} />
      <button type="button" className={styles.small} disabled={saving} aria-busy={saving} aria-label={value ? `${label}: ${t('pic_remove')}` : `${label}: ${t('pic_add')}`}
        onMouseDown={(e) => e.preventDefault()} onClick={() => (value ? onChange('') : input.current?.click())}>
        {value ? <><img src={value} alt="" /><i><CloseIcon size={12} aria-hidden="true" /></i></> : <AddPhotoIcon size={22} aria-hidden="true" />}
      </button>
    </>
  );
}
