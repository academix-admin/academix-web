'use client';

import { InfoIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useEffect } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useNav } from "@academix-admin/navigation-stack";
import { Header } from '@academix-admin/header';

export default function PaymentTitle({ onStateChange }: ComponentStateProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();

 // ✅ After
  useEffect(() => {
  onStateChange?.("data");
}, []);

  // Get current date in format "4 September"
  const getCurrentDate = (): string => {
    const date = new Date();
    const day = date.getDate();
    const month = date.toLocaleString(lang, { month: 'long' });

    return `${day} ${month}`;
  };


  const openRewardInfo = () =>{
      nav.push('rates_page');
  }

  return (
    <Header
      variant="title"
      theme={theme}
      title={t('today_text')}
      description={getCurrentDate()}
      descriptionPlacement="beside"
      actions={[
        {
          icon: <InfoIcon />,
          onClick: openRewardInfo,
          ariaLabel: 'Rates info',
        },
      ]}
    />
  );
}