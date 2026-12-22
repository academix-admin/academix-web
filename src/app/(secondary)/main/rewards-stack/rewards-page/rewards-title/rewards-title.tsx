'use client';

import { InfoIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useEffect } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useNav } from "@academix-admin/navigation-stack";
import { Header } from '@academix-admin/header';

export default function RewardsTitle({ onStateChange }: ComponentStateProps) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();

 // ✅ After
  useEffect(() => {
  onStateChange?.("data");
}, []);

  const openRewardInfo = () =>{
      nav.push('rewards_info');
  }


  return (
    <Header
      variant="title"
      theme={theme}
      title={t('reward_text')}
      description={t('surprises_awaits')}
      actions={[
        {
          icon: <InfoIcon />,
          onClick: openRewardInfo,
          ariaLabel: 'Rewards info',
        },
      ]}
    />
  );
}