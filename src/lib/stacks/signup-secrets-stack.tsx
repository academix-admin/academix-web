import { createStateStack } from '@academix-admin/state-stack';

/**
 * Sign-up's password and PIN, kept apart from the rest of the sign-up answers (`signup-stack`).
 *
 * The answers persist to the browser's storage for 10 minutes so a reload does not lose them; these
 * two never do. `persist: false` keeps them in memory only: no IndexedDB, no localStorage, no
 * message to other tabs. A reload forgets them and sign-up asks again at step 7. They share the
 * `signup_flow` scope, so clearing the flow clears them too.
 */
type SignupSecrets = {
  password: string;
  pin: string;
};

const EMPTY: SignupSecrets = { password: '', pin: '' };

const secretsMethods = {
  signupSecrets: {
    setPassword: (state: SignupSecrets, password: string) => ({ ...state, password }),
    setPin: (state: SignupSecrets, pin: string) => ({ ...state, pin }),
    clear: () => ({ ...EMPTY }),
  },
};

const { useStack } = createStateStack(secretsMethods);

const secretsConfig = {
  initial: EMPTY,
  persist: false,
  historyDepth: 1,
  clearOnZeroSubscribers: false,
};

export const useSignupSecrets = () => useStack('signupSecrets', secretsConfig, 'signup_flow');
