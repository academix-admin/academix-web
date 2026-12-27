import { useCallback, useEffect, useRef, useState } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { transactionSubscriptionManager, type TransactionChangeEvent } from '@/lib/managers/TransactionSubscriptionManager';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { TransactionModel, type BackendTransactionModel } from '@/models/transaction-model';
import { ensureSession } from '@/utils/checkers';
import { txCash } from '../../payment-stack/payment-ui/tx-words';

const PENDING = 'TransactionStatus.pending';
/** Money still between a bank and us: the payment service can be asked about it. A quiz entry settles by itself when the game ends. */
const waits = (x?: TransactionModel | null) => !!x && !!txCash(x) && [x.transactionSenderStatus, x.transactionReceiverStatus].includes(PENDING);

/** One payment. The history's own row shows at once, and a change here is written back to it; one the history does not hold is read by its id. */
export function useTransaction(id: string, lang: string, onGone: () => void) {
  const nav = useNav();
  const [list, , setList, { isHydrated }] = useTransactionModel(lang);
  const [own, , setOwn] = useDemandState<TransactionModel | null>(null, { key: `transaction:${id}`, scope: 'secondary_flow', deps: [lang] });
  const [failed, setFailed] = useState(false), [checking, setChecking] = useState(false), [said, setSaid] = useState<'still' | 'failed' | null>(null);
  const x = list.find((m) => m.transactionId === id) ?? own, now = useRef(x), busy = useRef(false);
  now.current = x;

  const settle = useCallback((sender?: string | null, receiver?: string | null) => {
    const put = (m: TransactionModel) => TransactionModel.from(m).copyWith({ transactionSenderStatus: sender ?? m.transactionSenderStatus, transactionReceiverStatus: receiver ?? m.transactionReceiverStatus });
    setOwn((was) => (was ? put(was) : was));
    setList((was) => (was.some((m) => m.transactionId === id) ? was.map((m) => (m.transactionId === id ? put(m) : m)) : was));
  }, [id, setList, setOwn]);

  const read = useCallback(async () => {
    setFailed(false);
    const { data, error } = await supabaseBrowser.rpc('fetch_user_transaction_by_id', { p_locale: lang, p_transaction_id: id });
    if (error || !data) return setFailed(true);
    setOwn(new TransactionModel(data as BackendTransactionModel));
  }, [id, lang, setOwn]);
  useEffect(() => { if (isHydrated && !now.current) void read(); }, [isHydrated, read]);

  /** Asks the payment service what happened. By hand it says so when nothing did. */
  const check = useCallback(async (byHand = false) => {
    if (busy.current || !waits(now.current)) return;
    busy.current = true; setSaid(null); if (byHand) setChecking(true);
    try {
      const jwt = await ensureSession();
      const r = await fetch('/api/refresh-transaction', { method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ transactionId: id }) });
      const { status, transaction_update: u } = await r.json();
      if (status !== 'RefreshStatus.success' || !u) throw new Error(status ?? 'no answer');
      settle(u.transaction_sender_status, u.transaction_receiver_status);
      if (byHand && u.transaction_sender_status === PENDING) setSaid('still');
    } catch (e) {
      console.error('[transaction] check', e);
      if (byHand) setSaid('failed');
    } finally { busy.current = false; setChecking(false); }
  }, [id, settle]);

  // Watched live while it waits; asked once when opened and each time they come back to it (from their bank's app, often).
  const waiting = waits(x);
  useEffect(() => {
    if (!waiting) return;
    if (transactionSubscriptionManager.addTransactionId(id, { override: false, update: false })) transactionSubscriptionManager.updateSubscription();
    void check();
    const seen = () => { if (!document.hidden) void check(); };
    document.addEventListener('visibilitychange', seen);
    return () => document.removeEventListener('visibilitychange', seen);
  }, [waiting, id, check]);
  usePageLifecycle(nav, { onResume: () => void check() }, [check]);
  useEffect(() => {
    const changed = ({ eventType, newRecord, oldRecordId }: TransactionChangeEvent) => {
      if (eventType === 'DELETE' && oldRecordId === id) return onGone();
      if (newRecord?.transactionId !== id) return;
      settle(newRecord.transactionSenderStatus, newRecord.transactionReceiverStatus);
      if (![newRecord.transactionSenderStatus, newRecord.transactionReceiverStatus].includes(PENDING)) transactionSubscriptionManager.removeTransactionId(id);
    };
    transactionSubscriptionManager.attachListener(changed);
    return () => transactionSubscriptionManager.removeListener(changed);
  }, [id, settle, onGone]);

  return { x, failed, read, waiting, checking, said, check };
}
