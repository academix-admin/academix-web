'use client';

import React, { useEffect, useState } from 'react';
import ProfileMenu from '../profile-menu/ProfileMenu';
import { useLanguage } from '@/context/LanguageContext';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useNav } from "@academix-admin/navigation-stack";

export default function ProfileLinks({ onStateChange }: ComponentStateProps) {
  const { t } = useLanguage();
    const nav = useNav();
    const isTop = nav.isTop();

  useEffect(() => {
    onStateChange?.('data');
  }, [onStateChange]);

  // Menu items data
    const [linksItems, setLinksItems] = useState([
      { id: 1, label: t('rules_text'), icon: 'rules' },
      { id: 2, label: t('payout_text'), icon: 'payout' },
      { id: 3, label: t('rates_text'), icon: 'rates' },
      { id: 4, label: t('reward_text'), icon: 'reward' },
      { id: 5, label: t('instructions_text'), icon: 'instructions' }
    ]);

  const handleItemClick = (itemId: number) => {
    // Add your click handling logic here
          switch(itemId) {
            case 1:
              nav.push('rules_page');
              break;
            case 2:
              nav.push('payout_page');
              break;
            case 3:
               nav.push('rates_page');
              break;
            case 4:
                nav.push('rewards_info');
              break;
            case 5:
                nav.push('instructions_page');
              break;
            default:
              break;
          }
  };

  const getIcon = (iconName: string) => {
    switch (iconName) {
      case 'rules':
        return (
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M14 2H6C4.9 2 4 2.9 4 4V20C4 21.1 4.9 22 6 22H18C19.1 22 20 21.1 20 20V8L14 2Z" fill="currentColor" opacity="0.2"/>
            <path d="M14 2V8H20" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"/>
            <path d="M16 13H8M16 17H8M10 9H8" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        );

      case 'payout':
        return (
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <rect x="2" y="5" width="20" height="14" rx="2" fill="currentColor" opacity="0.2"/>
            <circle cx="12" cy="12" r="3" stroke="currentColor" strokeWidth="2"/>
            <path d="M2 10H7M17 10H22M2 14H7M17 14H22" stroke="currentColor" strokeWidth="2" strokeLinecap="round"/>
          </svg>
        );

      case 'rates':
        return (
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M3 17V21M9 13V21M15 9V21M21 5V21" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"/>
            <circle cx="3" cy="17" r="2" fill="currentColor"/>
            <circle cx="9" cy="13" r="2" fill="currentColor"/>
            <circle cx="15" cy="9" r="2" fill="currentColor"/>
            <circle cx="21" cy="5" r="2" fill="currentColor"/>
          </svg>
        );

      case 'reward':
        return (
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M12 2L15.09 8.26L22 9.27L17 14.14L18.18 21.02L12 17.77L5.82 21.02L7 14.14L2 9.27L8.91 8.26L12 2Z" fill="currentColor"/>
          </svg>
        );

      case "instructions":
        return (
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <circle cx="12" cy="12" r="10" fill="currentColor" opacity="0.2"/>
            <path d="M12 16V12M12 8H12.01" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        );

      default:
        return null;
    }
  };



  return (
    <ProfileMenu
      title={t('links_text')}
      items={linksItems.map((item) => ({ id: item.id, label: item.label, icon: getIcon(item.icon) }))}
      onSelect={handleItemClick}
    />
  );
}