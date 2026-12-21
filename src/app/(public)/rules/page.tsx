'use client';

import { use, useEffect, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { getSupportedLang } from '@/context/LanguageContext';
import Image from 'next/image';
import Link from 'next/link';
import styles from './page.module.css';
import { useRouter } from 'next/navigation';
import { useSearchParams } from 'next/navigation';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { useAuthContext } from '@/providers/AuthProvider'
import { WarningIcon } from '@/components/Icons/Icons';
import { PoolCardGuide, PoolStages } from './RulesVisuals';


interface Config {
  showHeader: boolean;
  backgroundColor: Record<string, string> | null;
}

const iosConfig: Config = {
  showHeader: false,
  backgroundColor: { 'light': '#fff', 'dark': '#212121' }
};

const androidConfig: Config = {
  showHeader: false,
  backgroundColor: { 'light': '#fff', 'dark': '#232323' }
};

const quizConfig: Config = {
  showHeader: false,
  backgroundColor: null
};

const profileConfig: Config = {
  showHeader: false,
  backgroundColor: null
};

const defaultConfig: Config = {
  showHeader: true,
  backgroundColor: null
};

const getConfig = (req: string | null): Config => {
  const configMap: Record<string, Config> = {
    'ios': iosConfig,
    'android': androidConfig,
    'quiz': quizConfig,
    'profile': profileConfig
  };
  return configMap[req || ''] || defaultConfig;
};

// The rules, in plain words (ACADEMIX_PLAN 5.4b, 21 Dec). `visual` places a picture drawn in
// RulesVisuals: the card to check, and the five stages of a pool.
const rulesData = {
  en: {
    sections: [
      {
        type: "warning",
        content: "Before you join a pool, check the topic, the challenge, the game mode and the entry fee.",
        visual: "card"
      },
      {
        type: "warning",
        content: "Watch the pool's status so you don't miss the start."
      },
      { type: "visual", visual: "stages" },
      {
        title: "1. Waiting",
        items: [
          "The pool is open for players to join until it reaches its minimum.",
          "You can still leave before it starts."
        ]
      },
      {
        title: "2. Extended",
        items: [
          "If the minimum is not reached, the pool stays open a little longer.",
          "You can still leave.",
          "If the minimum is still not reached, the pool closes and every entry is refunded."
        ]
      },
      {
        title: "3. Starting",
        items: [
          "The pool is about to start: get ready.",
          "From now on you cannot leave, and entries are not refunded."
        ]
      },
      {
        title: "4. Live",
        items: [
          "The quiz is on: answer the questions."
        ]
      },
      {
        title: "5. Closed",
        items: [
          "The quiz has ended and answers are no longer accepted."
        ]
      },
      {
        type: "warning",
        content: "Redeem codes have their own rules, shown with each code."
      },
      {
        title: "Rewards by position",
        items: [
          "1st, 2nd, 3rd: you must finish in that exact place to share the payout.",
          "Top, Mid, Bot: you must finish in that part of the table to share the payout."
        ]
      }
    ]
  },
  fr: {
    sections: [
      {
        type: "warning",
        content: "Avant de rejoindre un pool, vérifiez le sujet, le défi, le mode de jeu et la mise.",
        visual: "card"
      },
      {
        type: "warning",
        content: "Surveillez le statut du pool pour ne pas manquer le départ."
      },
      { type: "visual", visual: "stages" },
      {
        title: "1. Attente",
        items: [
          "Le pool est ouvert aux joueurs jusqu'à ce qu'il atteigne son minimum.",
          "Vous pouvez encore partir avant le départ."
        ]
      },
      {
        title: "2. Prolongé",
        items: [
          "Si le minimum n'est pas atteint, le pool reste ouvert un peu plus longtemps.",
          "Vous pouvez encore partir.",
          "Si le minimum n'est toujours pas atteint, le pool se ferme et chaque mise est remboursée."
        ]
      },
      {
        title: "3. Démarrage",
        items: [
          "Le pool va commencer : préparez-vous.",
          "À partir de maintenant, vous ne pouvez plus partir et les mises ne sont pas remboursées."
        ]
      },
      {
        title: "4. En direct",
        items: [
          "Le quiz est lancé : répondez aux questions."
        ]
      },
      {
        title: "5. Fermé",
        items: [
          "Le quiz est terminé et les réponses ne sont plus acceptées."
        ]
      },
      {
        type: "warning",
        content: "Les codes promo ont leurs propres règles, indiquées avec chaque code."
      },
      {
        title: "Récompenses selon la place",
        items: [
          "1er, 2e, 3e : vous devez finir exactement à cette place pour partager le gain.",
          "Haut, Milieu, Bas : vous devez finir dans cette partie du classement pour partager le gain."
        ]
      }
    ]
  }
};

type StringOrNull = string | null;

interface Params {
  col: StringOrNull;
  lan: StringOrNull;
  req: StringOrNull;
  [key: string]: string | null;
}

const useAppParams = <
  T extends Record<string, StringOrNull> = Params
>(
  fallbackParams?: Partial<T>
): T => {
  const searchParams = useSearchParams();

  // ✅ Start with a clean object that only has string | null values
  const params: Record<string, StringOrNull> = {};

  if (fallbackParams) {
    for (const key in fallbackParams) {
      const value = fallbackParams[key];
      params[key] = value ?? null; // ✅ ensure no undefined
    }
  }

  // ✅ Merge URL search params
  searchParams.forEach((value, key) => {
    params[key] = value;
  });

  // ✅ Ensure all fallback keys exist
  if (fallbackParams) {
    for (const key of Object.keys(fallbackParams)) {
      if (!(key in params)) params[key] = null;
    }
  }

  return params as T;
};


interface RulesPageProps {
  searchParams: Promise<Partial<Params>>;
}

export default function Rules({ searchParams }: RulesPageProps) {
  const resolvedSearchParams = use(searchParams);
  const { col, lan, req } = useAppParams(resolvedSearchParams);
  const { theme } = useTheme();
  const { t, tNode, lang } = useLanguage();
  const { initialized, hasValidSession } = useAuthContext();
  const router = useRouter();
  const [canGoBack, setCanGoBack] = useState(false);

  const config = getConfig(req);
  const resolvedTheme = col || theme;
  const resolvedLang = getSupportedLang(lan);
  const rules = rulesData[resolvedLang as keyof typeof rulesData] || rulesData.en;
  const visualLang: 'en' | 'fr' = resolvedLang === 'fr' ? 'fr' : 'en';

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  // Determine background style - SIMPLIFIED APPROACH
  const getBackgroundStyle = (): React.CSSProperties => {
    if (config.backgroundColor && config.backgroundColor[resolvedTheme]) {
      return {
        background: config.backgroundColor[resolvedTheme],
        color: resolvedTheme === 'dark' ? '#ffffff' : '#000000'
      } as React.CSSProperties;
    }
    return {};
  };

  // Determine container class
  const getContainerClass = () => {
    const baseClass = styles.container;
    if (config.backgroundColor) {
      return baseClass; // Don't apply CSS class when using config background
    }
    return `${baseClass} ${styles[`container_${resolvedTheme}`]}`;
  };

  const goBack = () => {
    if (hasValidSession) { router.replace('/main'); return; }
    if (window.history.length <= 1) { router.replace('/main'); } else { router.back(); }
  };


  return (
    <main
      className={getContainerClass()}
      style={getBackgroundStyle()}
    >
      {config.showHeader && (
        <PinnedHeader
          title={t('rules_text', resolvedLang)}
          theme={resolvedTheme as 'light' | 'dark'}
          showBack={(canGoBack || hasValidSession)}
          onBack={goBack}
          rightContent={(
            (!hasValidSession) && (
              <Link className={styles.logoContainer} href="/">
              <Image
                className={styles.logo}
                src="/assets/image/academix-logo.png"
                alt="Academix Logo"
                width={40}
                height={40}
                priority
              />
            </Link>
            )
          )}
        />
      )}

      <div className={`${styles.innerBody} ${styles[`innerBody_${req}`]}`}>
        <div className={styles.rulesContainer}>
          {/* Rules Content */}
          <div className={styles.rulesContent}>
            {rules.sections.map((section, index) => (
              <div key={index} className={styles.ruleSection}>
                {section.type === "visual" ? (
                  <PoolStages lang={visualLang} />
                ) : section.type === "warning" ? (
                  <div className={`${styles.warningCard} ${styles[`warning_${resolvedTheme}`]}`}>
                    <div className={styles.warningHeader}>
                      <span className={styles.warningIcon}><WarningIcon /></span>
                      <span className={styles.warningText}>{section.content}</span>
                    </div>
                    {section.visual === "card" && <PoolCardGuide lang={visualLang} />}
                  </div>
                ) : (
                  <div className={`${styles.sectionCard} ${styles[`sectionCard_${resolvedTheme}`]}`}>
                    <h3 className={styles.sectionTitle}>{section.title}</h3>
                    <ul className={styles.sectionList}>
                      {section.items?.map((item, itemIndex) => (
                        <li key={itemIndex} className={styles.sectionItem}>
                          {item}
                        </li>
                      ))}
                    </ul>
                  </div>
                )}
              </div>
            ))}
          </div>
        </div>
      </div>
    </main>
  );
}