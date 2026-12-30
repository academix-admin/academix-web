'use client';

import type { ReactNode } from 'react';
import Guide, { GuideTable, useGuide, type GuideParams, type GuideSection } from '@/components/Guide/Guide';
import { CalendarIcon, FindIcon, FlagIcon, PersonAddIcon, PlayIcon, TicketIcon, TrendingUpIcon, TrophyIcon } from '@/components/Icons/Icons';

/**
 * How rewards work (rewritten 28 Dec 2026 on the live rules: _invite_01/_invite_03, _earn_01, _level_credit_rules, _trust_02, and play credit
 * that is used on its own since _wallet_01). `to` opens at a section: friends, streaks, milestones, level, watch, report, credit, academix.
 * The amounts here are the server's: change `_invite_rules` or `_level_credit_rules` and this page together.
 */
type Copy = { header: string; title: string; line: string; sections: GuideSection[]; friend: [string, string][]; friendNote: string };
const COPY: Record<'en' | 'fr', Copy> = {
  en: {
    header: 'Rewards', title: 'Get paid to come back', line: 'Two kinds of reward: money you can withdraw, and play credit that pays for your next game.',
    sections: [
      { id: 'friends', nav: 'Friends', title: 'Bring your friends', line: 'Share your link from Rewards. Whoever signs up with it is your friend here.', points: [
        'Their first paid game: 50 play credit each, if you were not in that game.',
        'Their first deposit: 10% of it as play credit for you, up to 300, once they have played 3 paid games without you.',
        'Every paid game after that: 15% of their part of the game fee, in money, for as long as they play. You must be 18 or over.'] },
      { id: 'streaks', nav: 'Streak', title: 'Keep your streak', line: 'Any visit keeps the day. Finish the streak for play credit.', points: [
        'Miss a day and it starts again.',
        'How long it is and what it pays depend on your role. Rewards shows yours.'] },
      { id: 'milestones', nav: 'Missions', title: 'Missions and medals', line: 'Missions are short goals. Medals are bigger ones.', points: [
        'Each shows how far you are, like “2 of 5”.',
        'When one is done, tap Collect for its stars.',
        'A few about paid games give play credit instead.'] },
      { id: 'level', nav: 'Levels', title: 'Go up a level', line: 'Playing moves you up. Each new level pays 50 play credit times the level: 100 at level 2, 150 at level 3.' },
      { id: 'watch', nav: 'Watch and hunt', title: 'Watch a sponsor, find a code', points: [
        'Watch a sponsor to the end for play credit, up to 5 a day.',
        'Hunts hide codes in posts, pages and videos. Follow the hint and type what you find.',
        'You need your own phone number on your account.'] },
      { id: 'report', nav: 'Report a mistake', title: 'Spot a wrong answer', line: 'Report it from the result. If you are right, you get 100 play credit and the places in that game are worked out again.' },
      { id: 'credit', nav: 'Play credit', title: 'How play credit works', points: [
        'It pays your entry on its own, the soonest to expire first. You can turn that off in Payment.',
        'It expires: after 7 days from friends, levels and reports, 30 from sponsors and hunts.',
        'You can’t withdraw it, but a prize you win with it is money.',
        'Each reward is paid from money set aside for it. If a pot is empty, that reward waits until it fills again.'] },
      { id: 'academix', nav: 'Your ratio', title: 'Academix Ratio', line: 'One number from 0 to 7 for your last 14 days: the days you came, where you finished and the points you earned. It falls when you stop for a while.' },
    ],
    friend: [['One friend, three 1v1 games at 300 a week', 'about 11 a week'], ['The same friend, over a year', 'about 585'], ['Ten friends like that', 'about 5,850 a year']],
    friendNote: 'In coins. An example, not a promise: it depends on what they play.',
  },
  fr: {
    header: 'Récompenses', title: 'Revenez, soyez récompensé', line: 'Deux récompenses : de l’argent à retirer, et du crédit de jeu qui paie votre prochain jeu.',
    sections: [
      { id: 'friends', nav: 'Amis', title: 'Amenez vos amis', line: 'Partagez votre lien depuis Récompenses. Qui s’inscrit avec devient votre ami ici.', points: [
        'Leur premier jeu payant : 50 de crédit de jeu chacun, si vous n’étiez pas dans ce jeu.',
        'Leur premier dépôt : 10 % en crédit de jeu pour vous, jusqu’à 300, après 3 jeux payants joués sans vous.',
        'Chaque jeu payant ensuite : 15 % de leur part des frais du jeu, en argent, tant qu’ils jouent. Il faut avoir 18 ans ou plus.'] },
      { id: 'streaks', nav: 'Série', title: 'Gardez votre série', line: 'Une visite suffit pour garder la journée. Finissez la série pour du crédit de jeu.', points: [
        'Un jour manqué, et elle recommence.',
        'Sa durée et sa valeur dépendent de votre rôle. Récompenses affiche les vôtres.'] },
      { id: 'milestones', nav: 'Missions', title: 'Missions et médailles', line: 'Les missions sont de petits objectifs. Les médailles sont plus grandes.', points: [
        'Chacun montre où vous en êtes, comme « 2 sur 5 ».',
        'Une fois terminé, touchez Prendre pour recevoir ses étoiles.',
        'Quelques-uns, sur les parties payantes, donnent du crédit de jeu.'] },
      { id: 'level', nav: 'Niveaux', title: 'Montez de niveau', line: 'Jouer vous fait monter. Chaque nouveau niveau rapporte 50 de crédit de jeu fois le niveau : 100 au niveau 2, 150 au niveau 3.' },
      { id: 'watch', nav: 'Sponsors et chasses', title: 'Regardez un sponsor, trouvez un code', points: [
        'Regardez un sponsor jusqu’au bout pour du crédit de jeu, jusqu’à 5 par jour.',
        'Les chasses cachent des codes dans des publications, des pages et des vidéos. Suivez l’indice et tapez ce que vous trouvez.',
        'Il faut votre propre numéro de téléphone sur votre compte.'] },
      { id: 'report', nav: 'Signaler une erreur', title: 'Repérez une réponse fausse', line: 'Signalez-la depuis le résultat. Si vous avez raison, vous recevez 100 de crédit de jeu et les places de ce jeu sont recalculées.' },
      { id: 'credit', nav: 'Crédit de jeu', title: 'Comment marche le crédit de jeu', points: [
        'Il paie votre entrée tout seul, le plus proche de l’expiration d’abord. Vous pouvez désactiver cela dans Paiement.',
        'Il expire : après 7 jours pour les amis, niveaux et signalements, 30 pour les sponsors et chasses.',
        'Il ne se retire pas, mais un prix gagné avec est de l’argent.',
        'Chaque récompense vient d’argent mis de côté pour elle. Si une cagnotte est vide, cette récompense attend qu’elle se remplisse.'] },
      { id: 'academix', nav: 'Votre ratio', title: 'Ratio Academix', line: 'Un nombre de 0 à 7 pour vos 14 derniers jours : vos jours de visite, vos places et vos points. Il baisse quand vous arrêtez un moment.' },
    ],
    friend: [['Un ami, trois jeux 1v1 à 300 par semaine', 'environ 11 par semaine'], ['Le même ami, sur un an', 'environ 585'], ['Dix amis comme lui', 'environ 5 850 par an']],
    friendNote: 'En pièces. Un exemple, pas une promesse : cela dépend de ce qu’ils jouent.',
  },
};
const ICONS: Record<string, ReactNode> = { friends: <PersonAddIcon />, streaks: <CalendarIcon />, milestones: <TrophyIcon />, level: <TrendingUpIcon />, watch: <PlayIcon />, report: <FlagIcon />, credit: <TicketIcon />, academix: <FindIcon /> };

export default function Rewards({ searchParams }: { searchParams: Promise<Partial<GuideParams>> }) {
  const view = useGuide(searchParams), copy = COPY[view.lang];
  return (
    <Guide view={view} header={copy.header} title={copy.title} line={copy.line} place="guide_rewards"
      sections={copy.sections.map((s) => ({ ...s, icon: ICONS[s.id], body: s.id === 'friends' ? <GuideTable rows={copy.friend} note={copy.friendNote} /> : undefined }))} />
  );
}
