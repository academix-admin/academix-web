'use client';

import { Fragment, useEffect, useState } from 'react';
import { ColumnBody } from '@academix-admin/navigation-stack';
import type { useSearchController } from '@academix-admin/search-viewer';
import { useLanguage } from '@/context/LanguageContext';
import PaidSoon from '@/components/PaidSoon/PaidSoon';
import { useOpen } from '@/lib/stacks/open-stack';
import actions from '@/styles/actions.module.css';
import styles from './quiz-page.module.css';
import { useComponentState, getComponentStatus } from '@/hooks/use-component-state';
import ErrorView from '@/components/ErrorView/ErrorView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import { Skeleton, SkeletonList } from '@/components/Skeleton/Skeleton';
import Link from 'next/link';
import GameTiles from '@/app/(public)/games/GameTiles';
import QuizPageTitle from './quiz-page-title/quiz-page-title';
import AvailableQuizTopics from './available-quiz-topics/available-quiz-topics';
import PublicQuizTopics from './public-quiz-topics/public-quiz-topics';
import ActiveQuizTopic from './active-quiz-topic/active-quiz-topic';

/** The Quiz tab's Games: the live and cash games, under the tab's bar. `search`: opened from the bar. */
export default function QuizGames({ search, onFree }: { search: ReturnType<typeof useSearchController>; /** To the free quizzes; undefined when there is no feed. */ onFree?: () => void }) {
  const { t } = useLanguage();
  const { games } = useOpen();

    const { compState, handleStateChange, resetComponentState } = useComponentState();

    // NOTE: no hide-then-reveal here. The quiz topic lists load based on visibility/scroll
    // (paginated), so hiding them with display:none during a reveal window stopped their
    // initial fetch and left the page blank. They render directly and manage their own
    // loading. (Duplicate state key for ActiveQuizTopic fixed → 'activeQuizTopic'.)

    // When every section has settled with NO data (all error / feature-unavailable / empty), the page
    // would otherwise be blank. Surface one clear aggregate view instead. `nonce` bumps to retry.
    const status = getComponentStatus(compState);
    const anyData = status.loadedCount > 0;
    const anyLoading = status.loadingCount > 0;
    // Content sections tracked below (keep in sync with the JSX): active + 3 public (games to join, only while they are open) + 3 available.
    const EXPECTED_SECTIONS = games ? 7 : 4;
    const allReported = compState.size >= EXPECTED_SECTIONS;
    // `settled` is now only a SAFETY fallback for the rare case a section never reports at all — the
    // verdict normally shows the instant every section has reported (no artificial 3.5s wait).
    const [settled, setSettled] = useState(false);
    const [nonce, setNonce] = useState(0);
    useEffect(() => {
      setSettled(false);
      const timer = window.setTimeout(() => setSettled(true), 3500);
      return () => window.clearTimeout(timer);
    }, [compState.size, status.loadedCount, status.errorCount, status.noneCount, status.loadingCount]);

    const nothing   = (allReported || settled) && !anyLoading && !anyData && compState.size > 0;
    const allErrored = nothing && status.errorCount > 0 && status.noneCount === 0;
    // Before any section has data and before we've settled into an empty/error verdict, show one loader
    // instead of a blank page (sections report 'none' while fetching, so a plain "any loading?" is false).
    const initialLoading = !anyData && !nothing;

  return (
    <ColumnBody>
      <div className={styles.mainContainer}>
      {/* The actions ALWAYS render and are deliberately NOT part of the content aggregate — they always have
          "data", so counting them kept anyData permanently true and suppressed the loader/empty/error state
          (a region-blocked page then showed a title over a blank body). They also stay outside the `nonce`
          Fragment so a retry does not remount them. */}
      <QuizPageTitle search={search} />

      {/* Something for everybody, whatever is on: these need no topic, no other player and no money. */}
      <section className={styles.quick} aria-labelledby="quick-games">
        <header><h2 id="quick-games">{t('gm_title')}</h2><Link href="/games">{t('gm_all')}</Link></header>
        <GameTiles />
      </section>

      {!games && <div className={styles.soon}><PaidSoon />{nothing && onFree && <button type="button" className={actions.primary} onClick={onFree}>{t('lh_play')}</button>}</div>}

      {initialLoading && (
        <Skeleton label={t('loading')} className={styles.skeleton}>
          <span className={styles.sections}><SkeletonList rows={3} /><SkeletonList rows={3} /></span>
        </Skeleton>
      )}

      {/* Nothing here is no fault while games are shut: the card above says so. */}
      {nothing && (games || allErrored) && (
        allErrored
          ? <div className={styles.aggregateState}>
              <ErrorView text={t('region_blocked_or_error')} buttonText={t('try_again')}
                         onButtonClick={() => { resetComponentState(); setSettled(false); setNonce(n => n + 1); }} />
            </div>
          : <div className={styles.aggregateState}>
              <NoResultsView text={t('quiz_none_open')} buttonText={t(onFree ? 'lh_play' : 'try_again')}
                             onButtonClick={onFree ?? (() => { resetComponentState(); setSettled(false); setNonce(n => n + 1); })} />
            </div>
      )}

      {/* Content sections stay mounted (they fetch on visibility); the aggregate above is purely additive
          and disappears the instant any section reports data. `nonce` remounts them on retry. */}
      <Fragment key={nonce}>
      {/* On a wide page the sections sit two-up (each row still scrolls in its own column); the
          active quiz spans both. On a phone the wrapper is display: contents. */}
      <div className={styles.sections}>
      <ActiveQuizTopic onStateChange={(state) => handleStateChange('activeQuizTopic', state)} />

      {games && <>
      <PublicQuizTopics onStateChange={(state) => handleStateChange('creatorPublicQuizTopics', state)} pType={'creator'} />

      <PublicQuizTopics onStateChange={(state) => handleStateChange('personalizedPublicQuizTopics', state)} pType={'personalized'} />

      <PublicQuizTopics onStateChange={(state) => handleStateChange('publicPublicQuizTopics', state)} pType={'public'} />
      </>}

      <AvailableQuizTopics onStateChange={(state) => handleStateChange('creatorAvailableQuizTopics', state)} pType={'creator'} />

      <AvailableQuizTopics onStateChange={(state) => handleStateChange('personalizedAvailableQuizTopics', state)} pType={'personalized'} />

      <AvailableQuizTopics onStateChange={(state) => handleStateChange('publicAvailableQuizTopics', state)} pType={'public'} />
      </div>
      </Fragment>

      </div>
    </ColumnBody>
  );
}
