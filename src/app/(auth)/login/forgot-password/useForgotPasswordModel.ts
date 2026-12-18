'use client';

import { useState } from 'react';
import { useAccountDetails } from '@/lib/stacks/login-stack';
import { useIdentifier } from '../../shared/IdentifierField';
import { browserRecoveryDeps, findRecovery, type FindRecoveryResult, type RecoveryDeps } from '../recovery/recovery-service';

/**
 * Forgot password's view model (pair E4; the app's UserForgotPasswordViewModel.findAccount). Holds
 * the identifier and finds the account; the page shows the result or moves on to recovery.
 */
export function useForgotPasswordModel(deps: RecoveryDeps = browserRecoveryDeps) {
  const { accountDetails, accountDetails$, __meta } = useAccountDetails();
  const identifier = useIdentifier(accountDetails.accountDetails, (model) =>
    accountDetails$.setField({ field: 'accountDetails', value: model }),
  );
  const [busy, setBusy] = useState(false);

  /** Finds the account; on success its recovery methods are kept for the next page. */
  const submit = async (): Promise<FindRecoveryResult | null> => {
    if (!identifier.ready || !accountDetails.accountDetails) return null;
    setBusy(true);
    const result = await findRecovery(accountDetails.accountDetails, deps);
    if (result.kind === 'found') accountDetails$.setField({ field: 'methods', value: result.methods });
    setBusy(false);
    return result;
  };

  return { identifier, busy, canSubmit: identifier.ready, submit, leave: () => __meta.clear() };
}
