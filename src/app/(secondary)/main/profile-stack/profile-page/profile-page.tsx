'use client';

import { useState, type ComponentType } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useHelpMe } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { useFeedTopics } from '@/lib/stacks/feed-stack';
import type { SealKind } from '@/components/Seal/Seal';
import {
  AboutIcon, BookmarkIcon, CashIcon, ClipboardIcon, CommentIcon, ComputerIcon, DocumentIcon, FlagIcon, GiftBoxIcon, HelpIcon, LockIcon, MegaphoneIcon,
  AddPhotoIcon, PlayIcon, SchoolIcon, ShieldIcon, TicketIcon, TrendingUpIcon, TrophyIcon, VerifiedIcon,
} from '@/components/Icons/Icons';
import cols from '@/styles/page-columns.module.css';
import ProfileMenu from './profile-menu/ProfileMenu';
import ProfileCard from './profile-card';
import Preferences, { SignOut } from './preferences';
import { groupsFor, tilesFor } from './places';
import styles from './profile-page.module.css';

const ICONS: Record<string, ComponentType<{ size?: number | string }>> = {
  about: AboutIcon, cash: CashIcon, device: ComputerIcon, document: DocumentIcon, flag: FlagIcon, gift: GiftBoxIcon, help: HelpIcon, lock: LockIcon,
  megaphone: MegaphoneIcon, message: CommentIcon, picture: AddPhotoIcon, play: PlayIcon, rules: ClipboardIcon, saved: BookmarkIcon, school: SchoolIcon, seal: VerifiedIcon, shield: ShieldIcon,
  ticket: TicketIcon, trend: TrendingUpIcon, trophy: TrophyIcon,
};
const icon = (name: string, size?: number) => { const I = ICONS[name]; return <I size={size} />; };

/**
 * Profile (owner, 27 Dec 2026): who you are on one bright card, what is yours as four tiles, then the account, the preferences and the
 * places to read, each group named in plain words. On a laptop you and what is yours stand beside the rest.
 */
export default function ProfilePage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const [seal, setSeal] = useState<SealKind>(null);
  nav.title(t('page_title_profile'));

  const feed = useFeedTopics(userData?.usersId, lang).topics.state === 'ready';
  const { me: help } = useHelpMe(userData?.usersId);
  const groups = groupsFor({ feed, administrator: userData?.usersRole?.rolesType === 'Roles.administrator', agent: !!help?.agent });
  const menu = (g: (typeof groups)[number]) => (
    <ProfileMenu
      key={g.id}
      flush
      title={t(g.title)}
      onSelect={(page) => void nav.push(page)}
      items={g.places.map((p) => ({
        id: p.page, label: t(p.page === 'get_verified' && seal ? 'pf_verified' : p.label), icon: icon(p.icon), detail: p.note && t(p.note),
      }))}
    />
  );
  return (
    <Scaffold appBar={<div className={cols.appBar}><Header variant="title" theme={theme} title={t('page_title_profile')} position="static" /></div>}>
      <div className={styles.page}>
        <div className={cols.cols}>
          <div className={cols.lead}>
            <ProfileCard onSeal={setSeal} />
            <section className={styles.tiles} aria-label={t('pf_yours')}>
              {tilesFor({ feed }).map((p) => (
                <button key={p.page} type="button" className={styles.tile} data-tone={p.tone} onClick={() => void nav.push(p.page)}>{icon(p.icon, 30)}<b>{t(p.label)}</b></button>
              ))}
            </section>
          </div>
          <div className={cols.rest}>
            {menu(groups[0])}
            <Preferences />
            {groups.slice(1).map(menu)}
            <SignOut />
          </div>
        </div>
      </div>
    </Scaffold>
  );
}
