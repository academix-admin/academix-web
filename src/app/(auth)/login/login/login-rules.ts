import { passwordRules, SIGN_IN_MIN_LENGTH } from '@/utils/password-rules';

/**
 * Login's rules: what was typed (shared with forgot password in `shared/login-identifier.ts`) and the
 * sign-in password check (the shared `password-rules.ts` at the sign-in length). Tested in
 * `login-rules.test.ts`; the app's UserLoginViewModel has the same rules (ACADEMIX_PLAN 5.5).
 */
export {
  classifyLogin,
  displayLogin,
  loginStatus,
  loginHelperKey,
  type LoginKind,
} from '../../shared/login-identifier';

/** The sign-in check: 6 characters, never raised (see `password-rules.ts`). */
export function checkPassword(value: string) {
  return passwordRules(value, SIGN_IN_MIN_LENGTH);
}
