'use client';

import { useCallback, useEffect, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useSignup, type Country, type Language } from '@/lib/stacks/signup-stack';
import { capitalize, getLastNameOrSingle } from '@/utils/textUtils';
import { filterByText, likelyCountry, likelyLanguage } from '../signup-rules';
import { browserSignupDeps, fetchCountries, fetchLanguages, type ListResult, type SignupDeps } from '../signup-service';

export type PickerState = 'initial' | 'loading' | 'empty' | 'error' | 'data';

/** A picker's state from its list, its search and its last load. */
function pickerState<T>(all: T[], shown: T[], last: PickerState): PickerState {
  if (all.length > 0) return shown.length > 0 ? 'data' : 'empty';
  return last;
}

/** What a finished load means for the picker. */
const stateOf = (r: ListResult<unknown>): PickerState => (r.kind === 'data' ? 'data' : r.kind === 'empty' ? 'empty' : 'error');

/**
 * Step 2's view model (country and language; the app's UserSignUpViewModel country and language
 * lists). The lists are kept for an hour in the signup scope, so reopening a picker is instant.
 */
export function useSignupStep2Model(deps: SignupDeps = browserSignupDeps) {
  const { lang } = useLanguage();
  const { signup, signup$, __meta } = useSignup();

  const [countries, demandCountries] = useDemandState<Country[]>([], {
    key: 'countries', scope: 'signup_flow', persist: true, ttl: 3600, deps: [lang],
  });
  const [languages, demandLanguages] = useDemandState<Language[]>([], {
    key: 'languages', scope: 'signup_flow', persist: true, ttl: 3600, deps: [lang],
  });
  const [countryLoad, setCountryLoad] = useState<PickerState>('initial');
  const [languageLoad, setLanguageLoad] = useState<PickerState>('initial');
  const [countryQuery, setCountryQuery] = useState('');
  const [languageQuery, setLanguageQuery] = useState('');

  const loadCountries = useCallback(() => {
    demandCountries(async ({ set, get }) => {
      if (get().length === 0) setCountryLoad('loading');
      const result = await fetchCountries(lang, deps);
      if (result.kind === 'data') set([...result.items].sort((a, b) => a.country_identity.localeCompare(b.country_identity, lang)));
      else if (result.kind === 'failed' && result.error) console.error('countries', result.error);
      setCountryLoad(stateOf(result));
    });
  }, [lang, deps, demandCountries]);

  const loadLanguages = useCallback(() => {
    demandLanguages(async ({ set, get }) => {
      if (get().length === 0) setLanguageLoad('loading');
      const result = await fetchLanguages(lang, deps);
      if (result.kind === 'data') set(result.items);
      else if (result.kind === 'failed' && result.error) console.error('languages', result.error);
      setLanguageLoad(stateOf(result));
    });
  }, [lang, deps, demandLanguages]);

  // Filled in from the phone, so most people only confirm. What they chose themselves is never replaced.
  const ready = __meta.isHydrated;
  useEffect(() => {
    if (!ready) return;
    loadCountries();
    loadLanguages();
  }, [ready, loadCountries, loadLanguages]);
  useEffect(() => {
    if (!ready || signup.country || countries.length === 0) return;
    const likely = likelyCountry(countries, Intl.DateTimeFormat().resolvedOptions().timeZone, navigator.languages ?? []);
    if (likely) signup$.setField({ field: 'country', value: likely });
  }, [ready, countries, signup.country, signup$]);
  useEffect(() => {
    if (!ready || signup.language || languages.length === 0) return;
    const likely = likelyLanguage(languages, lang);
    if (likely) signup$.setField({ field: 'language', value: likely });
  }, [ready, languages, signup.language, signup$, lang]);

  const shownCountries = filterByText(countries, countryQuery, (c) => [c.country_identity, c.country_phone_code, c.country_two_iso_code]);
  const shownLanguages = filterByText(languages, languageQuery, (l) => [l.language_identity, l.language_code]);

  return {
    firstName: capitalize(getLastNameOrSingle(signup.fullName)),
    /** Opened with no name (a reload after the 10 minutes): back to step 1. */
    needsStep1: !signup.fullName && __meta.isHydrated,
    country: signup.country,
    language: signup.language,
    countries: shownCountries,
    languages: shownLanguages,
    countryState: pickerState(countries, shownCountries, countryLoad),
    languageState: pickerState(languages, shownLanguages, languageLoad),
    searchCountries: setCountryQuery,
    searchLanguages: setLanguageQuery,
    loadCountries,
    loadLanguages,
    /** A new country clears the phone number (its prefix and length depend on the country). */
    chooseCountry: (country: Country) =>
      signup$.setField({ field: 'country', value: country }, { field: 'phoneNumber', value: '' }),
    chooseLanguage: (language: Language) => signup$.setField({ field: 'language', value: language }),
    canContinue: Boolean(signup.country && signup.language),
    advance: () => signup$.setStep(3),
  };
}
