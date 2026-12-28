'use client';

import Guide, { GuideTable, useGuide, type GuideParams, type GuideSection } from '@/components/Guide/Guide';
import { CashIcon, EditNoteIcon, SchoolIcon, ShieldIcon, TranslateIcon, BusinessIcon } from '@/components/Icons/Icons';
import type { ReactNode } from 'react';

/** About Academix (rewritten 28 Dec 2026; the first text was a draft that promised what we do not do). What it is, who makes it, what we hold to, where the money goes, who we are. */
type Copy = { header: string; title: string; line: string; try: string; sections: GuideSection[]; split: [string, string][]; company: [string, string][] };
const COPY: Record<'en' | 'fr', Copy> = {
  en: {
    header: 'About', title: 'What you know is worth something', line: 'Academix turns questions into a game you play with friends, and pays the people who are good at it.', try: 'See how it feels',
    sections: [
      { id: 'what', nav: 'What it is', title: 'A quiz you keep opening', line: 'Quizzes with a picture, a beat and a few questions, one after another. Answer free, make your own, or play for a prize.' },
      { id: 'who', nav: 'Who makes it', title: 'Made by people, checked by people', line: 'Players become creators, reviewers and translators.', points: [
        'Every question in a paid game is written by one person and checked by another.',
        'Anyone can report a wrong answer. We look at it and put it right.'] },
      { id: 'world', nav: 'Your language', title: 'In your language', line: 'Translators bring questions into the language they speak, and a reviewer who speaks it checks them. Academix itself is in English and French.' },
      { id: 'promise', nav: 'What we promise', title: 'What we promise', points: [
        'Knowledge decides, not luck. Everyone in a game gets the same questions.',
        'You see the entry, the fee and every prize before you pay.',
        'Nobody under 18 pays or is paid in money.',
        'Roles and verified marks are never for sale.'] },
      { id: 'money', nav: 'Where money goes', title: 'Where the money goes', line: 'Entries into a paid game are shared like this.' },
      { id: 'us', nav: 'Who we are', title: 'Who we are', line: 'Academix is built and run in Nigeria by Jimstech Innovations Nigeria Limited.' },
    ],
    split: [['The players', 'most of it, as prizes'], ['Who wrote, checked or translated the questions', 'paid for each question'], ['Academix', 'the rest, to run it and fund rewards']],
    company: [['Company', 'Jimstech Innovations Nigeria Limited'], ['Product', 'Academix'], ['Country', 'Nigeria']],
  },
  fr: {
    header: 'À propos', title: 'Ce que vous savez a de la valeur', line: 'Academix fait des questions un jeu entre amis, et paie ceux qui y sont bons.', try: 'Essayer',
    sections: [
      { id: 'what', nav: 'C’est quoi', title: 'Un quiz qu’on rouvre', line: 'Des quiz avec une image, un rythme et quelques questions, l’un après l’autre. Répondez gratuitement, créez le vôtre, ou jouez pour un prix.' },
      { id: 'who', nav: 'Qui le fait', title: 'Fait par des gens, vérifié par des gens', line: 'Les joueurs deviennent créateurs, réviseurs et traducteurs.', points: [
        'Chaque question d’un jeu payant est écrite par une personne et vérifiée par une autre.',
        'Tout le monde peut signaler une réponse fausse. Nous la regardons et la corrigeons.'] },
      { id: 'world', nav: 'Votre langue', title: 'Dans votre langue', line: 'Des traducteurs mettent les questions dans la langue qu’ils parlent, et un réviseur qui la parle les vérifie. Academix est en anglais et en français.' },
      { id: 'promise', nav: 'Nos promesses', title: 'Nos promesses', points: [
        'Le savoir décide, pas la chance. Tous les joueurs d’un jeu ont les mêmes questions.',
        'Vous voyez l’entrée, les frais et chaque prix avant de payer.',
        'Personne de moins de 18 ans ne paie ni n’est payé en argent.',
        'Les rôles et les badges de vérification ne sont jamais à vendre.'] },
      { id: 'money', nav: 'Où va l’argent', title: 'Où va l’argent', line: 'Les entrées d’un jeu payant sont partagées ainsi.' },
      { id: 'us', nav: 'Qui nous sommes', title: 'Qui nous sommes', line: 'Academix est conçu et géré au Nigeria par Jimstech Innovations Nigeria Limited.' },
    ],
    split: [['Les joueurs', 'la plus grande part, en prix'], ['Qui a écrit, vérifié ou traduit les questions', 'payé pour chaque question'], ['Academix', 'le reste, pour le faire tourner et financer les récompenses']],
    company: [['Société', 'Jimstech Innovations Nigeria Limited'], ['Produit', 'Academix'], ['Pays', 'Nigeria']],
  },
};
const ICONS: Record<string, ReactNode> = { what: <SchoolIcon />, who: <EditNoteIcon />, world: <TranslateIcon />, promise: <ShieldIcon />, money: <CashIcon />, us: <BusinessIcon /> };

export default function About({ searchParams }: { searchParams: Promise<Partial<GuideParams>> }) {
  const view = useGuide(searchParams), copy = COPY[view.lang];
  return (
    <Guide view={view} header={copy.header} title={copy.title} line={copy.line} place="guide_about" action={{ label: copy.try, href: '/play' }}
      sections={copy.sections.map((s) => ({ ...s, icon: ICONS[s.id], body: s.id === 'money' ? <GuideTable rows={copy.split} /> : s.id === 'us' ? <GuideTable rows={copy.company} /> : undefined }))} />
  );
}
