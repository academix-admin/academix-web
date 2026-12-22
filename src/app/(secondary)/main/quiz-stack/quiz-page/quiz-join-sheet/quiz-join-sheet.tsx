'use client';

import { useEffect, useState } from 'react';
import dynamic from 'next/dynamic';
import { TextInput } from '@academix-admin/forms';
import { useNav } from '@academix-admin/navigation-stack';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import styles from './quiz-join-sheet.module.css';

const Scanner = dynamic(() => import('@yudiel/react-qr-scanner').then((mod) => ({ default: mod.Scanner })), { ssr: false });

const CODE_LENGTH = 9;

/** A game's code from what was typed or scanned (a bare code, or a link that carries one). */
export function codeFrom(raw: string): string {
  const text = (raw || '').toUpperCase();
  const exact = text.replace(/[^A-Z0-9]/g, '');
  if (exact.length === CODE_LENGTH) return exact;
  const found = text.match(/[A-Z0-9]{9}(?![A-Z0-9])/g);
  return found ? found[found.length - 1] : exact.slice(0, CODE_LENGTH);
}

/**
 * Join with a code (5.4g, redesigned 22 Dec): type the game's code, or scan its QR. Typing comes
 * first (no camera prompt the moment the sheet opens); Join sits inside the field; a code that finds
 * nothing says so and keeps what you typed, so you can fix one letter. The camera starts only when
 * you choose Scan, and says what to do when the browser blocks it. The old sheet is in
 * _unused/academix-web/quiz-join-v1.
 */
export default function QuizJoinSheet({ onClose, onFound }: {
  onClose: () => void;
  onFound: (quiz: UserDisplayQuizTopicModel) => void;
}) {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const [mode, setMode] = useState<'type' | 'scan'>('type');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [missing, setMissing] = useState<string | null>(null);
  const [cameraBlocked, setCameraBlocked] = useState(false);

  const join = async (raw: string) => {
    const value = codeFrom(raw);
    if (!userData || busy || value.length !== CODE_LENGTH) return;
    setBusy(true);
    setMissing(null);
    try {
      const { data, error } = await supabaseBrowser.rpc('get_public_auth_quiz_pool', { p_locale: lang ?? '', p_pool_auth_code: value });
      if (error || data?.error || !data?.status || !data?.quiz_pool) {
        setCode(value);
        setMode('type');
        setMissing(value);
        return;
      }
      const quiz = new UserDisplayQuizTopicModel(data.quiz_pool);
      onFound(quiz);
      nav.push('quiz_commitment', { poolsId: quiz.quizPool?.poolsId, action: data.is_member === true ? 'active' : 'code' });
      onClose();
    } catch {
      setMissing(value);
    } finally {
      setBusy(false);
    }
  };

  // A full code joins by itself, as before.
  useEffect(() => {
    if (code.length === CODE_LENGTH && missing !== code) void join(code);
  }, [code]);

  return (
    <div className={styles.sheet}>
      <h2 className={styles.title}>{t('qj_code_title')}</h2>
      <p className={styles.lead}>{t('qj_code_lead')}</p>

      <div className={styles.modes} role="tablist" aria-label={t('qj_code_title')}>
        <button type="button" role="tab" aria-selected={mode === 'type'} className={mode === 'type' ? `${styles.mode} ${styles.modeOn}` : styles.mode}
          onClick={() => setMode('type')}>{t('qj_code_type')}</button>
        <button type="button" role="tab" aria-selected={mode === 'scan'} className={mode === 'scan' ? `${styles.mode} ${styles.modeOn}` : styles.mode}
          onClick={() => { setCameraBlocked(false); setMode('scan'); }}>{t('qj_code_scan')}</button>
      </div>

      {mode === 'type' ? (
        <form className={styles.form} onSubmit={(e) => { e.preventDefault(); void join(code); }}>
          <TextInput
            id="quiz-join-code"
            name="quiz-join-code"
            label={t('qj_code_label')}
            hint="ABC123XYZ"
            value={code}
            onChange={(v) => { setCode(codeFrom(v).slice(0, CODE_LENGTH)); if (missing) setMissing(null); }}
            transform="uppercase"
            maxLength={CODE_LENGTH}
            autoFocus
            helperText={missing ? t('qj_code_missing', { code: missing }) : t('qj_code_help', { n: String(CODE_LENGTH) })}
            status={missing ? 'error' : 'default'}
            inputProps={{ autoComplete: 'off', autoCorrect: 'off', spellCheck: false, enterKeyHint: 'go', inputMode: 'text' }}
            suffix={
              <button type="submit" className={authStyles.fieldAction} disabled={busy || code.length !== CODE_LENGTH}>
                {busy ? <span className={styles.spinner} aria-label={t('loading')} /> : t('qj_code_join')}
              </button>
            }
            classNames={{ ...authFieldClasses(missing ? 'error' : 'default'), input: `${authFieldClasses().input} ${styles.codeInput}` }}
          />
        </form>
      ) : (
        <div className={styles.scan}>
          {cameraBlocked ? (
            <div className={styles.blocked} role="status">
              <p className={styles.blockedTitle}>{t('qj_camera_off_title')}</p>
              <p className={styles.blockedBody}>{t('qj_camera_off_body')}</p>
              <button type="button" className={styles.quiet} onClick={() => setMode('type')}>{t('qj_code_type')}</button>
            </div>
          ) : (
            <>
              <div className={styles.camera}>
                <Scanner
                  onScan={(r) => { const v = r?.[0]?.rawValue; if (v) void join(v); }}
                  onError={() => setCameraBlocked(true)}
                  paused={busy}
                  constraints={{ facingMode: 'environment' }}
                  components={{ finder: false }}
                  styles={{ container: { width: '100%', height: '100%' }, video: { objectFit: 'cover' } }}
                />
                <span className={styles.frame} aria-hidden="true"><i /><i /><i /><i /></span>
              </div>
              <p className={styles.scanHint}>{busy ? t('loading') : t('qj_scan_hint')}</p>
            </>
          )}
        </div>
      )}
    </div>
  );
}
