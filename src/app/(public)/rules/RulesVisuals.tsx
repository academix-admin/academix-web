'use client';

import styles from './RulesVisuals.module.css';

/**
 * Pictures for the Rules page (ACADEMIX_PLAN 5.4b, 21 Dec; the owner asked for images on Rules and on
 * how Academix works). Drawn in code, not screenshots: they follow light and dark, stay sharp on any
 * screen, show nobody's real account, and translate with the page.
 */

type Lang = 'en' | 'fr';

const WORDS = {
  en: {
    cardTitle: 'What to check before you join',
    topic: 'Topic', topicValue: 'Champions League',
    challenge: 'Challenge', challengeValue: 'A-3 (3 questions)',
    mode: 'Game mode', modeValue: '1v1',
    entry: 'Entry', entryValue: '300 coins',
    join: 'Join',
    stagesTitle: 'A pool from start to end',
    stages: [
      { name: 'Waiting', note: 'Join or leave' },
      { name: 'Extended', note: 'Join or leave; refunded if too few' },
      { name: 'Starting', note: 'No leaving; no refunds' },
      { name: 'Live', note: 'Answer the questions' },
      { name: 'Closed', note: 'Results' },
    ],
  },
  fr: {
    cardTitle: 'À vérifier avant de rejoindre',
    topic: 'Sujet', topicValue: 'Ligue des champions',
    challenge: 'Défi', challengeValue: 'A-3 (3 questions)',
    mode: 'Mode de jeu', modeValue: '1c1',
    entry: 'Mise', entryValue: '300 pièces',
    join: 'Rejoindre',
    stagesTitle: 'Un pool du début à la fin',
    stages: [
      { name: 'Attente', note: 'Rejoindre ou partir' },
      { name: 'Prolongé', note: 'Rejoindre ou partir ; remboursé si trop peu' },
      { name: 'Démarrage', note: 'Plus de départ ; pas de remboursement' },
      { name: 'En direct', note: 'Répondre aux questions' },
      { name: 'Fermé', note: 'Résultats' },
    ],
  },
} as const;

/** A sample quiz card with the four things to check marked. */
export function PoolCardGuide({ lang }: { lang: Lang }) {
  const w = WORDS[lang];
  const rows: [string, string][] = [[w.topic, w.topicValue], [w.challenge, w.challengeValue], [w.mode, w.modeValue], [w.entry, w.entryValue]];
  return (
    <figure className={styles.figure} aria-label={w.cardTitle}>
      <figcaption className={styles.caption}>{w.cardTitle}</figcaption>
      <div className={styles.card}>
        <div className={styles.cardTop}>
          <span className={styles.avatar} aria-hidden="true">CL</span>
          <span className={styles.cardName}>{w.topicValue}</span>
        </div>
        <dl className={styles.checks}>
          {rows.map(([k, v], i) => (
            <div key={k} className={styles.check}>
              <dt><span className={styles.num} aria-hidden="true">{i + 1}</span>{k}</dt>
              <dd>{v}</dd>
            </div>
          ))}
        </dl>
        <span className={styles.joinMock} aria-hidden="true">{w.join}</span>
      </div>
    </figure>
  );
}

/** The five stages of a pool, coloured by what you can still do. */
export function PoolStages({ lang }: { lang: Lang }) {
  const w = WORDS[lang];
  const tone = ['open', 'open', 'locked', 'live', 'done'] as const;
  return (
    <figure className={styles.figure} aria-label={w.stagesTitle}>
      <figcaption className={styles.caption}>{w.stagesTitle}</figcaption>
      <ol className={styles.stages}>
        {w.stages.map((s, i) => (
          <li key={s.name} className={`${styles.stage} ${styles[tone[i]]}`}>
            <span className={styles.dot} aria-hidden="true">{i + 1}</span>
            <span className={styles.stageName}>{s.name}</span>
            <span className={styles.stageNote}>{s.note}</span>
          </li>
        ))}
      </ol>
    </figure>
  );
}
