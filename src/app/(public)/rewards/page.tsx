'use client';

import { use, useEffect, useLayoutEffect, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage, getSupportedLang } from '@/context/LanguageContext';
import PinnedHeader from '@/components/PinnedHeader/PinnedHeader';
import { useAuthContext } from '@/providers/AuthProvider';
import styles from './page.module.css';

/**
 * How rewards work (ACADEMIX_PLAN 5.4b, rewritten 22 Dec 2026 on the live rules: _invite_01/_invite_03,
 * _earn_02). One page for everyone: the public /rewards link, the in-app Reward info page
 * (rewards-info), and the Flutter app, which shows this page in a web view (req=ios|android, lan,
 * col). `to` jumps to a section: academix, streaks, milestones, friends, credit.
 */
type Section = { id: string; nav: string; title: string; lede: string; points: string[]; note?: string; example?: [string, string][] };
type Copy = { title: string; intro: string; sections: Section[] };

const COPY: Record<'en' | 'fr', Copy> = {
  en: {
    title: 'How rewards work',
    intro: 'Everything you can earn on Academix, and how. Prizes and your share from friends are money you can withdraw; everything else is play credit for quiz entries.',
    sections: [
      {
        id: 'academix-ratio', nav: 'Academix Ratio', title: 'Academix Ratio',
        lede: 'One number, from 0 to 7, for how you have played over the last 14 days.',
        points: [
          'Days you check in on Rewards count.',
          'Where you finish in quizzes counts: the top places count most.',
          'The points you earn in quizzes add up.',
        ],
        note: 'It rises as you play and check in, and falls back when you stop for a while.',
      },
      {
        id: 'streaks', nav: 'Streaks', title: 'Daily streaks',
        lede: 'Tap in every day. A full streak pays a play-credit code.',
        points: [
          'Open Rewards and tap today to check in.',
          'Each day in a row adds one to your streak. Miss a day and it starts again from 1.',
          'Reach the end of your streak and you get a play-credit code. How long it is and what it pays depend on your role; Rewards shows yours.',
        ],
      },
      {
        id: 'milestones', nav: 'Missions', title: 'Missions and achievements',
        lede: 'Goals to reach, each with a reward you claim.',
        points: [
          'Missions are short goals, such as playing your first quiz.',
          'Achievements are bigger ones, such as finishing in the top category.',
          'Each one shows your progress as "2 of 5". When it is done, tap Claim to get its play-credit code.',
        ],
      },
      {
        id: 'friends', nav: 'Friends', title: 'Invite friends and earn',
        lede: 'Share your link from Rewards. Whoever signs up with it starts as your friend, and they can remove you if they want.',
        points: [
          'Their first paid quiz: you both get 50 to play with. It counts on a quiz you are not in.',
          'Their first deposit, any amount: you get 10% of it, up to 300, to play with, once they have played 3 paid quizzes without you.',
          'Every paid quiz they play after that: you earn 15% of their part of the platform charge, for as long as they play. It goes to your balance, and you can withdraw it (18 and over).',
          'Your Friends list shows what each friend has earned you.',
        ],
        example: [
          ['A friend plays three 1v1 quizzes at 300 a week', 'about 11 a week to you'],
          ['Over a year', 'about 585 from that one friend'],
          ['Ten friends who play like that', 'about 5,850 a year'],
        ],
      },
      {
        id: 'credit', nav: 'Play credit', title: 'Play credit',
        lede: 'Codes from streaks, missions, achievements and invites.',
        points: [
          'Use a code when you enter a paid quiz: it takes that much off the entry.',
          'Each code is yours alone, works once, and expires (invite credit lasts 7 days).',
          'Play credit can’t be withdrawn. Prizes and your share from friends can.',
        ],
      },
    ],
  },
  fr: {
    title: 'Comment fonctionnent les récompenses',
    intro: 'Tout ce que vous pouvez gagner sur Academix, et comment. Les prix et votre part sur vos amis peuvent être retirés ; le reste est du crédit de jeu pour les quiz.',
    sections: [
      {
        id: 'academix-ratio', nav: 'Ratio Academix', title: 'Ratio Academix',
        lede: 'Un nombre, de 0 à 7, pour votre jeu des 14 derniers jours.',
        points: [
          'Les jours où vous pointez dans Récompenses comptent.',
          'Votre place dans les quiz compte : les premières places comptent le plus.',
          'Les points gagnés dans les quiz s’additionnent.',
        ],
        note: 'Il monte quand vous jouez et pointez, et redescend quand vous arrêtez un moment.',
      },
      {
        id: 'streaks', nav: 'Séries', title: 'Séries quotidiennes',
        lede: 'Pointez chaque jour. Une série complète rapporte un code de crédit de jeu.',
        points: [
          'Ouvrez Récompenses et touchez aujourd’hui pour pointer.',
          'Chaque jour d’affilée ajoute un à votre série. Un jour manqué, elle repart de 1.',
          'Au bout de votre série, vous recevez un code de crédit de jeu. Sa durée et sa valeur dépendent de votre rôle ; Récompenses affiche les vôtres.',
        ],
      },
      {
        id: 'milestones', nav: 'Missions', title: 'Missions et succès',
        lede: 'Des objectifs à atteindre, chacun avec une récompense à réclamer.',
        points: [
          'Les missions sont de petits objectifs, comme jouer votre premier quiz.',
          'Les succès sont plus grands, comme finir dans la meilleure catégorie.',
          'Chacun affiche votre progression, « 2 sur 5 ». Une fois terminé, touchez Réclamer pour obtenir son code.',
        ],
      },
      {
        id: 'friends', nav: 'Amis', title: 'Invitez des amis et gagnez',
        lede: 'Partagez votre lien depuis Récompenses. Qui s’inscrit avec devient votre ami, et peut vous retirer s’il le souhaite.',
        points: [
          'Leur premier quiz payant : vous recevez chacun 50 pour jouer, sur un quiz où vous n’êtes pas.',
          'Leur premier dépôt, quel qu’il soit : vous recevez 10 %, jusqu’à 300, pour jouer, après 3 quiz payants joués sans vous.',
          'Chaque quiz payant qu’ils jouent ensuite : vous gagnez 15 % de leur part des frais de la plateforme, tant qu’ils jouent. Cela va sur votre solde, et vous pouvez le retirer (18 ans et plus).',
          'Votre liste d’amis montre ce que chacun vous a rapporté.',
        ],
        example: [
          ['Un ami joue trois quiz 1v1 à 300 par semaine', 'environ 11 par semaine pour vous'],
          ['Sur un an', 'environ 585 grâce à cet ami'],
          ['Dix amis qui jouent ainsi', 'environ 5 850 par an'],
        ],
      },
      {
        id: 'credit', nav: 'Crédit de jeu', title: 'Crédit de jeu',
        lede: 'Les codes des séries, missions, succès et invitations.',
        points: [
          'Utilisez un code en entrant dans un quiz payant : il réduit d’autant l’entrée.',
          'Chaque code est à vous seul, sert une fois, et expire (le crédit d’invitation dure 7 jours).',
          'Le crédit de jeu ne se retire pas. Les prix et votre part sur vos amis, si.',
        ],
      },
    ],
  },
};

type Params = { col: string | null; lan: string | null; req: string | null; to: string | null };

export default function Rewards({ searchParams }: { searchParams: Promise<Partial<Params>> }) {
  const given = use(searchParams);
  const query = useSearchParams();
  const col = query.get('col') ?? given.col ?? null;
  const lan = query.get('lan') ?? given.lan ?? null;
  const req = query.get('req') ?? given.req ?? null;
  const to = query.get('to') ?? given.to ?? null;
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { hasValidSession } = useAuthContext();
  const router = useRouter();
  const [canGoBack, setCanGoBack] = useState(false);
  const resolvedLang = (getSupportedLang(lan) || lang) === 'fr' ? 'fr' : 'en';
  const copy = COPY[resolvedLang];
  const [active, setActive] = useState(copy.sections[0].id);
  // The page stands alone (public link, app web view) or sits inside the signed-in app (req=reward).
  const standalone = req !== 'reward';
  const showHeader = !req;

  useEffect(() => { setCanGoBack(window.history.length > 1); }, []);

  // The app's web view passes its theme; follow it without changing the visitor's saved choice.
  useEffect(() => {
    if (col !== 'dark' && col !== 'light') return;
    document.documentElement.classList.toggle('dark', col === 'dark');
  }, [col]);

  const jump = (id: string, smooth = true) => {
    setActive(id);
    document.getElementById(id)?.scrollIntoView({ behavior: smooth ? 'smooth' : 'auto', block: 'start' });
  };

  useLayoutEffect(() => {
    const raw = to || window.location.hash.replace('#', '');
    if (!raw) return;
    const id = raw === 'academix' ? 'academix-ratio' : raw;
    requestAnimationFrame(() => requestAnimationFrame(() => jump(id)));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [to]);

  const goBack = () => {
    if (hasValidSession || window.history.length <= 1) router.replace('/main');
    else router.back();
  };

  return (
    <main className={standalone && showHeader ? `${styles.page} ${styles.standalone}` : styles.page}>
      {showHeader && (
        <PinnedHeader
          title={t('reward_text', resolvedLang)}
          theme={(col || theme) as 'light' | 'dark'}
          showBack={canGoBack || hasValidSession}
          onBack={goBack}
          rightContent={!hasValidSession && (
            <Link className={styles.logoLink} href="/">
              <Image src="/assets/image/academix-logo.png" alt="Academix" width={36} height={36} priority />
            </Link>
          )}
        />
      )}

      <div className={styles.inner}>
        <header className={styles.top}>
          <h1 className={styles.title}>{copy.title}</h1>
          <p className={styles.intro}>{copy.intro}</p>
        </header>

        <nav className={styles.tabs} aria-label={copy.title}>
          {copy.sections.map((s) => (
            <button key={s.id} type="button" className={active === s.id ? `${styles.tab} ${styles.tabOn}` : styles.tab} onClick={() => jump(s.id)}>
              {s.nav}
            </button>
          ))}
        </nav>

        {copy.sections.map((s) => (
          <section key={s.id} id={s.id} className={styles.section} aria-labelledby={`${s.id}-title`}>
            <h2 id={`${s.id}-title`} className={styles.h2}>{s.title}</h2>
            <p className={styles.lede}>{s.lede}</p>
            <ul className={styles.points}>
              {s.points.map((p) => <li key={p}>{p}</li>)}
            </ul>
            {s.example && (
              <dl className={styles.example}>
                {s.example.map(([k, v]) => (
                  <div key={k}><dt>{k}</dt><dd>{v}</dd></div>
                ))}
              </dl>
            )}
            {s.note && <p className={styles.note}>{s.note}</p>}
          </section>
        ))}
      </div>
    </main>
  );
}
