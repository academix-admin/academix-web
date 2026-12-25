'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { RadioGroup, SelectField } from '@academix-admin/forms';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import CustomScrollDatePicker from '@academix-admin/scroll-date-picker';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthChoiceLabel, AuthHeading, AuthStepProgress, authChoiceClasses, authSelectClasses, authStyles } from '@/components/AuthShell/AuthShell';
import DialogCancel from '@/components/DialogCancel';
import { CalendarIcon, ChevronDownIcon } from '@/components/Icons/Icons';
import { SIGNUP_STEPS } from '../signup-rules';
import SocialSignOut from '../shared/SocialSignOut';
import { useSignupStep4Model, type Gender } from './useSignupStep4Model';
import styles from './step4.module.css';
import { Chosen, GenderFigure } from '@/components/ChoiceMark/ChoiceMark';

/**
 * Sign-up step 4 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepFourScreen): date of birth from
 * a wheel in a sheet, gender as two cards on the page. The view draws `useSignupStep4Model`.
 */
export default function SignUpStep4() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const model = useSignupStep4Model();
  const [canGoBack, setCanGoBack] = useState(false);
  const [sheetId, sheet, sheetOpen] = useBottomController();

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  useEffect(() => {
    if (model.needsStep1 && isTop) nav.go('step1');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.needsStep1, isTop]);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!model.canContinue) return;
    model.advance();
    nav.push('step5');
  };

  const shown = model.birthday
    ? new Intl.DateTimeFormat(lang, { day: 'numeric', month: 'long', year: 'numeric' }).format(model.birthday)
    : undefined;
  const tooYoung = model.birthdayState === 'tooYoung';

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()}>
      <AuthStepProgress step={4} total={SIGNUP_STEPS} />
      <AuthHeading
        title={t('signup_about_title')}
        subtitle={model.firstName ? t('signup_about_subtitle', { name: model.firstName }) : t('signup_about_subtitle_plain')}
      />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <SelectField
          id="birthday"
          label={t('signup_birthday_label')}
          value={shown && <Chosen mark={<CalendarIcon />}>{shown}</Chosen>}
          placeholder={t('choose')}
          trailing={<ChevronDownIcon />}
          onOpen={sheet.open}
          status={tooYoung ? 'error' : 'default'}
          helperText={tooYoung ? t('signup_birthday_too_young') : undefined}
          classNames={{ ...authSelectClasses, helper: styles.error }}
        />

        <p className={styles.groupLabel} id="gender-label">{t('signup_gender_label')}</p>
        <RadioGroup
          name="gender"
          value={model.gender ?? undefined}
          onChange={(value) => model.chooseGender(value as Gender)}
          options={(['Male', 'Female'] as Gender[]).map((g) => ({
            value: g,
            label: <AuthChoiceLabel icon={<GenderFigure gender={g} />} title={t(g === 'Male' ? 'gender_male' : 'gender_female')} />,
          }))}
          classNames={authChoiceClasses}
        />

        <button type="submit" className={authStyles.primary} disabled={!model.canContinue}>
          {t('continue')}
        </button>
      </form>
      <SocialSignOut />

      <BottomViewer
        historyRoute="signup-birthday"
        id={sheetId}
        isOpen={sheetOpen}
        onClose={sheet.close}
        ariaLabel={t('signup_birthday_label')}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '520px' }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <div className={styles.sheet}>
          <h2 className={styles.sheetTitle}>{t('signup_birthday_label')}</h2>
          <CustomScrollDatePicker
            onChange={model.chooseBirthday}
            quickDate={false}
            opacity={0.5}
            itemExtent={36}
            useMagnifier
            magnification={1.3}
            textSize={18}
            height={180}
            startFromDate={model.pickerStart}
            maxDate={model.latestBirthday}
            backgroundColor="var(--bg)"
            primaryTextColor="var(--ink)"
            secondaryTextColor="var(--muted)"
            todayText={t('today_text')}
            yesterdayText={t('yesterday_text')}
          />
          <button type="button" className={authStyles.primary} onClick={sheet.close}>
            {t('done')}
          </button>
        </div>
      </BottomViewer>
    </AuthShell>
  );
}
