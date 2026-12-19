'use client';

import { useSignup } from '@/lib/stacks/signup-stack';
import { capitalize, getLastNameOrSingle } from '@/utils/textUtils';
import { birthdayPickerStart, birthdayState, latestSignupBirthday } from '../signup-rules';

export type Gender = 'Male' | 'Female';

/** The stack keeps the birthday as a Date, but a reload brings it back as a string. */
const asDate = (value: Date | string | null): Date | null => (value ? (typeof value === 'string' ? new Date(value) : value) : null);

/**
 * Step 4's view model (date of birth and gender; the app's UserSignUpViewModel chooseBirthday /
 * chooseGender). Sign-up is from 5 (D15).
 */
export function useSignupStep4Model(today: Date = new Date()) {
  const { signup, signup$, __meta } = useSignup();
  const birthday = asDate(signup.birthday);
  const state = birthdayState(birthday, today);
  return {
    firstName: capitalize(getLastNameOrSingle(signup.fullName || '')),
    needsStep1: !signup.fullName && __meta.isHydrated,
    birthday,
    birthdayState: state,
    latestBirthday: latestSignupBirthday(today),
    /** Where the wheel opens: the chosen date, or the 18th birthday. */
    pickerStart: birthday ?? birthdayPickerStart(today),
    gender: (signup.gender as Gender | null) ?? null,
    chooseBirthday: (date: Date) => signup$.setField({ field: 'birthday', value: date }),
    chooseGender: (gender: Gender) => signup$.setField({ field: 'gender', value: gender }),
    canContinue: (state === 'minor' || state === 'adult') && Boolean(signup.gender),
    advance: () => signup$.setStep(5),
  };
}
