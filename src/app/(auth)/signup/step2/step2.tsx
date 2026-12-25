'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { SelectField } from '@academix-admin/forms';
import { useSelectionController } from '@academix-admin/selection-viewer';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, AuthStepProgress, authSelectClasses, authStyles } from '@/components/AuthShell/AuthShell';
import PickerSheet, { PickerRow } from '@/components/PickerSheet/PickerSheet';
import { ChevronDownIcon } from '@/components/Icons/Icons';
import { SIGNUP_STEPS } from '../signup-rules';
import SocialSignOut from '../shared/SocialSignOut';
import { useSignupStep2Model } from './useSignupStep2Model';
import { Chosen, CountryFlag, LanguageMark } from '@/components/ChoiceMark/ChoiceMark';

/**
 * Sign-up step 2 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepTwoScreen): country and
 * language, each chosen from a searchable PickerSheet. The view draws `useSignupStep2Model`.
 */
export default function SignUpStep2() {
  const { t } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const model = useSignupStep2Model();
  const [canGoBack, setCanGoBack] = useState(false);
  const [languageId, languagePicker, languageOpen] = useSelectionController();
  const [countryId, countryPicker, countryOpen] = useSelectionController();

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
    nav.push('step3');
  };

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()}>
      <AuthStepProgress step={2} total={SIGNUP_STEPS} />
      <AuthHeading title={t('signup_place_title')} subtitle={model.firstName ? t('signup_place_subtitle', { name: model.firstName }) : t('signup_place_subtitle_plain')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <SelectField
          id="country"
          label={t('signup_country_label')}
          value={model.country && <Chosen mark={<CountryFlag iso={model.country.country_two_iso_code} size={26} />}>{model.country.country_identity}</Chosen>}
          placeholder={t('choose')}
          trailing={<ChevronDownIcon />}
          onOpen={() => {
            model.loadCountries();
            countryPicker.open();
          }}
          classNames={authSelectClasses}
        />
        <SelectField
          id="language"
          label={t('signup_language_label')}
          value={model.language && <Chosen mark={<LanguageMark code={model.language.language_code} size={26} />}>{model.language.language_identity}</Chosen>}
          placeholder={t('choose')}
          trailing={<ChevronDownIcon />}
          onOpen={() => {
            model.loadLanguages();
            languagePicker.open();
          }}
          classNames={authSelectClasses}
        />

        <button type="submit" className={authStyles.primary} disabled={!model.canContinue}>
          {t('continue')}
        </button>
      </form>
      <SocialSignOut />

      <PickerSheet
        id={countryId}
        isOpen={countryOpen}
        onClose={countryPicker.close}
        historyRoute="signup-country"
        title={t('signup_country_label')}
        searchPlaceholder={t('search_countries')}
        onSearch={model.searchCountries}
        state={model.countryState}
        onRetry={model.loadCountries}
      >
        {model.countries.map((country) => (
          <PickerRow
            key={country.country_id}
            title={country.country_identity}
            detail={`${country.country_two_iso_code} · ${country.country_phone_code}`}
            mark={<CountryFlag iso={country.country_two_iso_code} size={32} />}
            selected={country.country_id === model.country?.country_id}
            onClick={() => {
              model.chooseCountry(country);
              countryPicker.close();
            }}
          />
        ))}
      </PickerSheet>

      <PickerSheet
        id={languageId}
        isOpen={languageOpen}
        onClose={languagePicker.close}
        historyRoute="signup-language"
        title={t('signup_language_label')}
        searchPlaceholder={t('search_languages')}
        onSearch={model.searchLanguages}
        state={model.languageState}
        onRetry={model.loadLanguages}
      >
        {model.languages.map((language) => (
          <PickerRow
            key={language.language_id}
            title={language.language_identity}
            mark={<LanguageMark code={language.language_code} size={32} />}
            detail={language.language_code}
            selected={language.language_id === model.language?.language_id}
            onClick={() => {
              model.chooseLanguage(language);
              languagePicker.close();
            }}
          />
        ))}
      </PickerSheet>
    </AuthShell>
  );
}
