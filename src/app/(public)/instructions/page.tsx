'use client';

import { useOpen } from '@/lib/stacks/open-stack';
import { useEffect, useState } from 'react';
import Guide, { useGuide, type GuideParams, type GuideSection } from '@/components/Guide/Guide';
import { useLanguage } from '@/context/LanguageContext';
import { publicList } from '@/lib/public-lists';
import { describeRules, roleName, type PublicLadderRole } from '@/utils/roleLadder';
import styles from './page.module.css';

/**
 * How Academix works (rewritten 28 Dec 2026; the first text was a draft from before the feed, creators' quizzes and play credit). Six steps,
 * in the order a new person meets them: free first, money later. How each role is reached comes from the server. One page for everyone: the
 * public link, the front page, the signed-in page and the Flutter app's web view.
 */
type Copy = { header: string; title: string; line: string; /** While paid games are shut. */ free: string; freeRoles: string; try: string; roles: { free: string; checked: string; only: string; invited: string }; sections: GuideSection[] };
const COPY: Record<'en' | 'fr', Copy> = {
  en: {
    header: 'How to play', title: 'Answer. Share. Win.', line: 'Start free, with no account. Play for prizes when you are ready.', free: 'Start free, with no account.', freeRoles: 'Roles are earned, never bought. Answer well and the next one opens.', try: 'Answer one now',
    roles: { free: 'Everyone starts here', checked: 'then Academix checks you', only: 'Academix checks who you are', invited: 'By invitation' },
    sections: [
      { id: 'start', nav: 'Start free', title: 'Start free', line: 'Open Quizzes and answer. Each one has a picture, a beat and a few questions.', points: [
        'Practice is free too: pick a topic and answer as many as you like.',
        'Sign up to keep your score, follow people and get your streak.',
        'Under 18? A parent or guardian says yes first, from a link we send them.'] },
      { id: 'make', nav: 'Make your own', title: 'Make a quiz and share it', line: 'Add a picture, a beat and your questions, then send the link on WhatsApp.', points: [
        'Friends open it and answer without an account.',
        'You see who played and who came first.',
        'Make a group for a class, a church or your friends, and keep one table for all your quizzes.'] },
      { id: 'prize', nav: 'Play for a prize', title: 'Play for a prize', line: 'For people of 18 and over. You see the entry and every prize before you join.', points: [
        'Add money in Payment. It becomes coins, at the rate shown on the page.',
        'Pick a topic and a game: one against one, or many players.',
        'Everyone gets the same questions, one at a time. The most right answers wins, then the fastest.',
        'If too few people join, the game is cancelled and your entry comes back.'] },
      { id: 'earn', nav: 'Earn play credit', title: 'Earn play credit', line: 'It pays for entries, and what you win with it is real money.', points: [
        'Come back every day, finish missions, invite friends, watch a sponsor.',
        'It is used first when you join a game. You can turn that off.'] },
      { id: 'out', nav: 'Take money out', title: 'Take your money out', line: 'Prizes go to your balance as soon as the game is settled.', points: [
        'Withdraw to a bank or mobile money account in your own name.',
        'The fee and what arrives are shown before you confirm.'] },
      { id: 'roles', nav: 'Grow into a role', title: 'Grow into a role', line: 'Roles are earned, never bought. Write, check or translate questions, and earn each time a paid game uses your work.' },
    ],
  },
  fr: {
    header: 'Comment jouer', title: 'Répondez. Partagez. Gagnez.', line: 'Commencez gratuitement, sans compte. Jouez pour des prix quand vous êtes prêt.', free: 'Commencez gratuitement, sans compte.', freeRoles: 'Les rôles se méritent, ils ne s’achètent pas. Répondez bien et le suivant s’ouvre.', try: 'Répondre maintenant',
    roles: { free: 'Tout le monde commence ici', checked: 'puis Academix vérifie', only: 'Academix vérifie qui vous êtes', invited: 'Sur invitation' },
    sections: [
      { id: 'start', nav: 'Gratuit', title: 'Commencez gratuitement', line: 'Ouvrez Quiz et répondez. Chacun a une image, un rythme et quelques questions.', points: [
        'L’entraînement est gratuit aussi : choisissez un sujet et répondez autant que vous voulez.',
        'Inscrivez-vous pour garder votre score, suivre des gens et lancer votre série.',
        'Moins de 18 ans ? Un parent ou tuteur donne d’abord son accord, avec un lien que nous lui envoyons.'] },
      { id: 'make', nav: 'Créer', title: 'Créez un quiz et partagez-le', line: 'Ajoutez une image, un rythme et vos questions, puis envoyez le lien sur WhatsApp.', points: [
        'Vos amis l’ouvrent et répondent sans compte.',
        'Vous voyez qui a joué et qui est premier.',
        'Créez un groupe pour une classe, une église ou vos amis, avec un seul classement pour tous vos quiz.'] },
      { id: 'prize', nav: 'Jouer pour un prix', title: 'Jouez pour un prix', line: 'À partir de 18 ans. Vous voyez l’entrée et chaque prix avant de rejoindre.', points: [
        'Ajoutez de l’argent dans Paiement. Il devient des pièces, au taux affiché.',
        'Choisissez un sujet et un jeu : un contre un, ou à plusieurs.',
        'Tout le monde a les mêmes questions, une à la fois. Le plus de bonnes réponses gagne, puis le plus rapide.',
        'S’il y a trop peu de joueurs, le jeu est annulé et votre entrée vous revient.'] },
      { id: 'earn', nav: 'Crédit de jeu', title: 'Gagnez du crédit de jeu', line: 'Il paie vos entrées, et ce que vous gagnez avec est de l’argent réel.', points: [
        'Revenez chaque jour, finissez des missions, invitez des amis, regardez un sponsor.',
        'Il est utilisé en premier quand vous rejoignez un jeu. Vous pouvez le désactiver.'] },
      { id: 'out', nav: 'Retirer', title: 'Retirez votre argent', line: 'Les prix vont sur votre solde dès que le jeu est réglé.', points: [
        'Retirez vers un compte bancaire ou mobile money à votre nom.',
        'Les frais et le montant reçu s’affichent avant de confirmer.'] },
      { id: 'roles', nav: 'Obtenir un rôle', title: 'Obtenez un rôle', line: 'Les rôles se méritent, ils ne s’achètent pas. Écrivez, vérifiez ou traduisez des questions, et gagnez chaque fois qu’un jeu payant utilise votre travail.' },
    ],
  },
};

export default function Instructions({ searchParams }: { searchParams: Promise<Partial<GuideParams>> }) {
  const view = useGuide(searchParams), { t } = useLanguage(), copy = COPY[view.lang], { games } = useOpen();
  const [roles, setRoles] = useState<PublicLadderRole[]>([]);
  useEffect(() => {
    let here = true;
    void publicList<PublicLadderRole[]>('roles', { l: view.lang }).then(({ data }) => { if (here && data) setRoles(data); });
    return () => { here = false; };
  }, [view.lang]);
  const how = (r: PublicLadderRole) => {
    const rules = describeRules(r.role_rules, (k, p) => t(k, p ?? {}, view.lang));
    return r.role_route === 'RoleRoute.signup' ? copy.roles.free : r.role_route === 'RoleRoute.invite' ? copy.roles.invited
      : r.role_route === 'RoleRoute.verify' ? (rules ? `${rules}, ${copy.roles.checked}` : copy.roles.only) : rules;
  };
  const list = roles.length > 0 && <ul className={styles.roles}>{roles.map((r) => <li key={r.roles_id}><b>{roleName(r.roles_checker, (k, p) => t(k, p ?? {}, view.lang), view.lang)}</b><span>{how(r)}</span></li>)}</ul>;
  return (
    <Guide view={view} header={copy.header} title={copy.title} line={games ? copy.line : copy.free} place="guide_play" numbered action={{ label: copy.try, href: '/play' }}
      sections={copy.sections.filter((s) => games || !['prize', 'earn', 'out'].includes(s.id)).map((s) => (s.id === 'roles' ? { ...s, line: games ? s.line : copy.freeRoles, body: list } : s))} />
  );
}
