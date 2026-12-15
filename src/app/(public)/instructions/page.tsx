'use client';

import { use, useEffect, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { getSupportedLang } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { PublicLadderRole, describeRoute, describeRules, displayRoleName } from '@/utils/roleLadder';
import Image from 'next/image';
import Link from 'next/link';
import { renderBoldMarkup } from '@/utils/richText';
import styles from './page.module.css';
import { useRouter, useSearchParams } from 'next/navigation';
import { useAuthContext } from '@/providers/AuthProvider';
import { Header } from '@academix-admin/header';

interface Config {
  showHeader: boolean;
  showTitle: boolean;
  showDescription: boolean;
  backgroundColor: Record<string, string> | null;
}

const iosConfig: Config = { showHeader: false, showTitle: false, showDescription: false, backgroundColor: { 'light': '#fff', 'dark': '#212121' } };
const androidConfig: Config = { showHeader: false, showTitle: false, showDescription: false, backgroundColor: { 'light': '#fff', 'dark': '#232323' } };
const profileConfig: Config = { showHeader: false, showTitle: false, showDescription: false, backgroundColor: null };
const landingConfig: Config = { showHeader: false, showTitle: true, showDescription: true, backgroundColor: null };
const defaultConfig: Config = { showHeader: true, showTitle: false, showDescription: false, backgroundColor: null };

const getConfig = (req: string | null): Config => {
  const configMap: Record<string, Config> = { 'ios': iosConfig, 'android': androidConfig, 'profile': profileConfig, 'landing': landingConfig };
  return configMap[req || ''] || defaultConfig;
};

type StringOrNull = string | null;
interface Params { col: StringOrNull; lan: StringOrNull; req: StringOrNull; [key: string]: string | null; }

const useAppParams = <T extends Record<string, StringOrNull> = Params>(fallbackParams?: Partial<T>): T => {
  const searchParams = useSearchParams();
  const params: Record<string, StringOrNull> = {};
  if (fallbackParams) { for (const key in fallbackParams) { params[key] = fallbackParams[key] ?? null; } }
  searchParams.forEach((value, key) => { params[key] = value; });
  if (fallbackParams) { for (const key of Object.keys(fallbackParams)) { if (!(key in params)) params[key] = null; } }
  return params as T;
};

interface InstructionsPageProps { searchParams: Promise<Partial<Params>>; }

interface StepColors { light: string; dark: string; }
interface StepConfig {
  title: string;
  colors: { background: StepColors; number: StepColors; title: StepColors; text: StepColors; };
  items: string[];
  typeBackground?: StepColors;
  types?: string[];
}

export default function Instructions({ searchParams }: InstructionsPageProps) {
  const resolvedSearchParams = use(searchParams);
  const { col, lan, req } = useAppParams(resolvedSearchParams);
  const { theme } = useTheme();
  const { t, tNode } = useLanguage();
  const { initialized, hasValidSession } = useAuthContext();
  const router = useRouter();
  const [canGoBack, setCanGoBack] = useState(false);
  const [roles, setRoles] = useState<PublicLadderRole[]>([]);
  const [selectedRoleIndex, setSelectedRoleIndex] = useState(0);

  const config = getConfig(req);
  const resolvedTheme = col || theme;
  const resolvedLang = getSupportedLang(lan);
  const tl = (key: string, params?: Record<string, string | number>) => t(key, params ?? {}, resolvedLang);
  // Roles are earned, not bought: everyone starts on the sign-up role, the picker shows how each
  // other role is reached (fetch_role_ladder_public; requirements are server config).
  const startRole = roles.find(r => r.role_route === 'RoleRoute.signup');
  const selectedRole = roles[selectedRoleIndex];
  
  const stepsConfig: StepConfig[] = [
    { 
      title: t('sign_up', resolvedLang), 
      colors: { background: { light: '#E8F0FF', dark: '#0D1B2A' }, number: { light: '#1A73E8', dark: '#1A73E8' }, title: { light: '#1A73E8', dark: '#A5CCFF' }, text: { light: '#1A73E8', dark: '#A5CCFF' } }, 
      items: [
        t('step_create_account', resolvedLang),
        ...(startRole ? [t('step_start_as_role', { role: startRole.roles_identity }, resolvedLang)] : []),
        ...(roles.length > 1 ? [t('step_explore_roles', resolvedLang)] : []),
        ...(selectedRole && selectedRole.role_route !== 'RoleRoute.signup' ? [t('step_reach_role', { role: selectedRole.roles_identity, how: (selectedRole.role_route === 'RoleRoute.earn' && describeRules(selectedRole.role_rules, tl)) || describeRoute(selectedRole, tl) }, resolvedLang)] : []),
      ], 
      typeBackground: { light: '#1A73E8', dark: '#2563EB' }, 
      types: roles.map(role => role.roles_identity)
    },
    { 
      title: t('step_complete_account', resolvedLang), 
      colors: { background: { light: '#EDFDF2', dark: '#0F1F17' }, number: { light: '#2F855A', dark: '#2F855A' }, title: { light: '#2F855A', dark: '#88E3B5' }, text: { light: '#2F855A', dark: '#88E3B5' } }, 
      items: [
        t('step_verify_details', resolvedLang),
        t('step_obtain_kyc', resolvedLang),
      ] 
    },
    { 
      title: t('step_setup_profile', resolvedLang), 
      colors: { background: { light: '#E6FAF8', dark: '#0D1F1E' }, number: { light: '#319795', dark: '#319795' }, title: { light: '#319795', dark: '#98D7D6' }, text: { light: '#319795', dark: '#98D7D6' } }, 
      items: [t('step_setup_profile_preferences', resolvedLang), t('step_topup_wallet', resolvedLang)] 
    },
    { 
      title: t('step_play_quiz', resolvedLang), 
      colors: { background: { light: '#F5EAFE', dark: '#1A0D2A' }, number: { light: '#9F7AEA', dark: '#9F7AEA' }, title: { light: '#9F7AEA', dark: '#C1A5FA' }, text: { light: '#9F7AEA', dark: '#C1A5FA' } }, 
      items: [t('step_join_quiz_challenge', resolvedLang), t('step_answer_best', resolvedLang)] 
    },
    { 
      title: t('step_get_rewarded', resolvedLang), 
      colors: { background: { light: '#FFF9E6', dark: '#2A210D' }, number: { light: '#D69E2E', dark: '#D69E2E' }, title: { light: '#D69E2E', dark: '#FFDA8F' }, text: { light: '#D69E2E', dark: '#FFDA8F' } }, 
      items: [t('step_get_paid_lose', resolvedLang), t('step_refer_friends', resolvedLang), t('step_earn_streaks', resolvedLang), t('step_redeem_missions', resolvedLang)] 
    },
    { 
      title: t('step_earn_value', resolvedLang), 
      colors: { background: { light: '#F7F7F7', dark: '#1A1A1A' }, number: { light: '#000000', dark: '#000000' }, title: { light: '#000000', dark: '#DCD5D5' }, text: { light: '#000000', dark: '#DCD5D5' } }, 
      items: [t('step_exchange_tokens', resolvedLang), t('step_view_statistics', resolvedLang)] 
    }
  ];

  const getThemeColor = (colors: StepColors) => colors[resolvedTheme as keyof StepColors] || colors.light;

  useEffect(() => { setCanGoBack(window.history.length > 1); }, []);

  useEffect(() => {
    async function fetchRoles() {
      try {
        const { data, error } = await supabaseBrowser.rpc('fetch_role_ladder_public', {
          p_locale: resolvedLang,
        });
        if (error) throw error;
        const list = ((data ?? []) as PublicLadderRole[]).map(r => ({ ...r, roles_identity: displayRoleName(r.roles_identity, resolvedLang) }));
        setRoles(list);
        // Open the picker on the first role a person works towards, not the one everyone has.
        const firstToReach = list.findIndex(r => r.role_route !== 'RoleRoute.signup');
        setSelectedRoleIndex(firstToReach >= 0 ? firstToReach : 0);
      } catch (error) {
        console.error('Error fetching roles:', error);
      }
    }
    fetchRoles();
  }, [resolvedLang]);

  const getBackgroundStyle = (): React.CSSProperties => {
    if (config.backgroundColor && config.backgroundColor[resolvedTheme]) {
      return { background: config.backgroundColor[resolvedTheme], color: resolvedTheme === 'dark' ? '#ffffff' : '#000000' } as React.CSSProperties;
    }
    return {};
  };

  const getContainerClass = () => {
    const baseClass = styles.container;
    if (config.backgroundColor) return `${baseClass} ${styles[`container_${req}`]}`;
    return `${baseClass} ${styles[`container_${resolvedTheme}`]} ${styles[`container_${req}`]}`;
  };

  const goBack = () => {
    if (hasValidSession) { router.replace('/main'); return; }
    if (window.history.length <= 1) { router.replace('/main'); } else { router.back(); }
  };

  return (
    <main className={getContainerClass()} style={getBackgroundStyle()}>
      {config.showHeader && (
        <Header
        title={t('instructions_text', resolvedLang)}
        theme={resolvedTheme as 'light' | 'dark'}
        showBack={(canGoBack || hasValidSession)}
        onBack={goBack}
        rightContent={(
          (!hasValidSession) && (
            <Link className={styles.logoContainer} href="/">
                <Image className={styles.logo} src="/assets/image/academix-logo.png" alt="Academix Logo" width={40} height={40} priority />
              </Link>
          )
        )}
      />
      )}

      <div className={`${styles.innerBody} ${req ? styles[`innerBody_${req}`] : ''}`}>
        {config.showTitle && (
          <h1 className={`${styles.bigTitle} ${styles[`bigTitle_${resolvedTheme}`]}`}>
            {tNode('what_academix_title', {
              academix: <span className={`${styles.academixText} ${styles[`academixText_${resolvedTheme}`]}`}>Academix</span>
            }, resolvedLang)}
          </h1>
        )}
        {config.showDescription && (
          <h4 className={`${styles.description} ${styles[`description_${resolvedTheme}`]}`}>
            {t('what_academix_is_desc', resolvedLang)}
          </h4>
        )}
        <div className={styles.stepsContainer}>
          {stepsConfig.map((step, index) => (
            <div key={index} className={styles.step} style={{ backgroundColor: getThemeColor(step.colors.background) }}>
              <div className={styles.stepHeader}>
                <span className={styles.stepNumber} style={{ backgroundColor: getThemeColor(step.colors.number), color: '#fff' }}>{index + 1}</span>
                <h3 className={styles.stepTitle} style={{ color: getThemeColor(step.colors.title) }}>{step.title}</h3>
              </div>
              <ul className={styles.stepItems}>
                {step.items.map((item, i) => (
                  <li key={i} className={styles.stepItem} style={{ color: getThemeColor(step.colors.text) }}>
                    <span>{renderBoldMarkup(item, { color: getThemeColor(step.colors.title) })}</span>
                  </li>
                ))}
              </ul>
              {step.types && <select className={styles.stepSelect} style={{ backgroundColor: step.typeBackground?.[resolvedTheme as keyof StepColors] || getThemeColor(step.colors.title) }} value={selectedRoleIndex} onChange={(e) => setSelectedRoleIndex(Number(e.target.value))}>{step.types.map((type, i) => <option key={i} value={i}>{type}</option>)}</select>}
            </div>
          ))}
        </div>
      </div>
    </main>
  );
}