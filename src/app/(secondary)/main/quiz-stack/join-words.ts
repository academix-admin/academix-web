/**
 * A join that did not go through, in words (5.4c, 22 Dec). The join and commit screens showed the raw
 * status ("PoolStatus.pool_full"). Returns an i18n key.
 */
export function joinFailureKey(status: string | null | undefined): string {
  switch (status) {
    case 'PoolStatus.pool_full': return 'qj_full';
    case 'PoolStatus.pool_no_longer_available':
    case 'PoolStatus.invalid_pool': return 'qj_gone';
    case 'PoolStatus.other_active': return 'qj_other_active';
    case 'PoolStatus.duplicate': return 'qj_duplicate';
    case 'PoolStatus.insufficient_questions': return 'qj_no_questions';
    case 'PoolStatus.unavailable': return 'qj_unavailable';
    case 'Payment.insufficient_balance': return 'qj_balance';
    case 'Payment.temporary_block': return 'qj_on_hold';
    case 'Payment.adults_only': return 'qj_adults_only';
    case 'Feature.unavailable': return 'feature_unavailable';
    case 'Region.blocked': return 'region_blocked';
    default: return 'qj_failed';
  }
}
