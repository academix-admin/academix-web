import PracticeFab from '@/components/PracticeFab/PracticeFab';
import RefCapture from '@/components/RefCapture/RefCapture';
import styles from './layout.module.css';

/**
 * The public pages (rules, instructions, rates, payout, about, help, rewards, terms, privacy) lay
 * out against their own width, as the app's pages do: this wrapper is the `page` size container
 * their CSS queries. Inside the app the same page components are rendered by the shell, whose page
 * area is also `page`, so there they follow the sidebar too. Changes no URL (a route group).
 */
export default function PublicLayout({ children }: { children: React.ReactNode }) {
  return <div className={styles.page}>{children}<PracticeFab /><RefCapture /></div>;
}
