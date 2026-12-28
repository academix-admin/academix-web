import { CashIcon, FlagIcon, HelpIcon, TipIcon } from '@/components/Icons/Icons';
import type { Kind } from '@/lib/help/help-rules';
import styles from './Help.module.css';

const ICONS = { broken: FlagIcon, money: CashIcon, question: HelpIcon, idea: TipIcon };
/** What a message is about, as a picture. */
export default function KindTile({ kind }: { kind: Kind }) { const I = ICONS[kind]; return <span className={styles.tile} data-kind={kind} aria-hidden="true"><I size={22} /></span>; }
