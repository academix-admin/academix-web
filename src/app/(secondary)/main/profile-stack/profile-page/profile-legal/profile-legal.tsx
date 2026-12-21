'use client';

import React, { useEffect, useState } from 'react';
import ProfileMenu from '../profile-menu/ProfileMenu';
import { useLanguage } from '@/context/LanguageContext';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useNav } from "@academix-admin/navigation-stack";

export default function ProfileAccounts({ onStateChange }: ComponentStateProps) {
  const { t } = useLanguage();
    const nav = useNav();
    const isTop = nav.isTop();

  useEffect(() => {
    onStateChange?.('data');
  }, [onStateChange]);

  // Menu items data
    const [contactItems, setContactItems] = useState([
      { id: 1, label: t('privacy_policy'), icon: 'privacy' },
      { id: 2, label: t('terms_of_service'), icon: 'terms' }
    ]);

  const handleItemClick = (itemId: number) => {
    // Add your click handling logic here
          switch(itemId) {
            case 1:
              nav.push('privacy_page');
              break;
            case 2:
                nav.push('terms_page');
              break;
            default:
              break;
          }
  };

  const getIcon = (iconName: string) => {
    switch (iconName) {
      case 'privacy':
        return (
          <svg fill="none" height="20" viewBox="0 0 20 20" width="20" xmlns="http://www.w3.org/2000/svg">
            <path d="M10 0L2 3V9C2 13.55 5.84 17.74 10 19C14.16 17.74 18 13.55 18 9V3L10 0ZM10 10H16C15.53 13.25 13.42 16.1 10 17.41V10H4V4.3L10 2.19V10Z" fill="currentColor" />
          </svg>
        );
      case 'terms':
        return (
          <svg fill="none" height="20" viewBox="0 0 20 20" width="20" xmlns="http://www.w3.org/2000/svg">
            <path d="M13 2H6C4.9 2 4 2.9 4 4V16C4 17.1 4.9 18 6 18H14C15.1 18 16 17.1 16 16V7L13 2ZM14 16H6V4H12V8H14V16ZM8 13H12V15H8V13ZM8 10H12V12H8V10Z" fill="currentColor" />
          </svg>
        );
      default:
        return null;
    }
  };

  return (
    <ProfileMenu
      title={t('legal')}
      items={contactItems.map((item) => ({ id: item.id, label: item.label, icon: getIcon(item.icon) }))}
      onSelect={handleItemClick}
    />
  );
}