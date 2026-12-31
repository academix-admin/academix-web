'use client';

import Guide, { useGuide, type GuideParams, type GuideSection } from '@/components/Guide/Guide';
import { PoolCardGuide, PoolStages } from './RulesVisuals';

/**
 * The rules of paid games (rewritten 28 Dec 2026; the first text was a draft from before one question at a time, play credit and prize
 * checks). Every line is what the server does: joining and leaving (_quiz_02), one question at a time by our clock (_quiz_03), places
 * (_quiz_01), prizes (reward_pool_quiz), checks (_quiz_04), one PIN a sitting (_quiz_05). Change the rule and this page together.
 */
type Copy = { header: string; title: string; line: string; sections: GuideSection[] };
const COPY: Record<'en' | 'fr', Copy> = {
  en: {
    header: 'Rules', title: 'Fair, and the same for everyone', line: 'The rules of games you pay to enter. Free quizzes and practice need only one: be kind.',
    sections: [
      { id: 'who', nav: 'Who can play', title: 'Who can play', points: [
        'You must be 18 or over to pay to enter or to be paid in money.',
        'One person, one account. Never let someone else play as you.',
        'You can be in one paid game at a time.'] },
      { id: 'join', nav: 'Joining', title: 'Before you join', line: 'Check four things on the card, then join with your PIN.', points: [
        'Your entry is set aside when you join. It is taken only when the game starts.',
        'Play credit pays first, then your balance.',
        'After a right PIN you can join up to 5 games in 30 minutes without typing it again.'] },
      { id: 'stages', nav: 'Start to end', title: 'From joining to the result', points: [
        'You can leave, and get your entry back, until the game says Starting.',
        'Too few players? It waits a little longer. Still too few, it is cancelled and every entry comes back.',
        'A full game starts in about 5 seconds.'] },
      { id: 'play', nav: 'Answering', title: 'While you play', line: 'Questions come one at a time, and the choices appear after a moment to read.', points: [
        'Our clock counts your time, not your phone’s.',
        'When time runs out, the question counts as missed.',
        'Lost your network? Open the game again. It goes on from where you are, but the time keeps running.'] },
      { id: 'places', nav: 'Places', title: 'How places are decided', points: [
        'Most right answers comes first.',
        'The same number right? Whoever finished first, by our clock, is ahead.',
        'If nobody picks a single answer, nobody wins and every entry comes back.'] },
      { id: 'prizes', nav: 'Prizes', title: 'Prizes', line: 'You see every prize before you join, and on the Payout page.', points: [
        'One against one: the winner takes the bigger prize, the other player gets a smaller one.',
        'Many players: the first places win set prizes. The rest is shared by everyone after them, more for a higher place.',
        'A prize is money, even when play credit paid your entry.'] },
      { id: 'fair', nav: 'Fair play', title: 'Fair play', line: 'Leaving the app, copying the question, sharing answers, or playing against your own second account is cheating.', points: [
        'If a game looks wrong, the prize waits while people check it. We never decide from one sign alone.',
        'Most checks end within 72 hours. If nobody has decided by then, you are paid.',
        'Taking a prize away needs two of our staff to agree.'] },
      { id: 'wrong', nav: 'Something wrong', title: 'If something is wrong', points: [
        'A wrong question or answer: report it from the result. We look at it and put it right.',
        'A game that could not start: your entry comes back on its own.'] },
      { id: 'out', nav: 'Taking money out', title: 'Taking money out', points: [
        'Only to a bank or mobile money account in your own name.',
        'After a forgotten PIN is reset, withdrawals wait 24 hours to protect you.',
        'Play credit itself can’t be withdrawn. What you win with it can.'] },
    ],
  },
  fr: {
    header: 'Règles', title: 'Justes, et les mêmes pour tous', line: 'Les règles des jeux payants. Les quiz gratuits et l’entraînement n’en ont qu’une : soyez aimable.',
    sections: [
      { id: 'who', nav: 'Qui peut jouer', title: 'Qui peut jouer', points: [
        'Il faut avoir 18 ans ou plus pour payer une entrée ou être payé en argent.',
        'Une personne, un compte. Ne laissez jamais quelqu’un jouer à votre place.',
        'Un seul jeu payant à la fois.'] },
      { id: 'join', nav: 'Rejoindre', title: 'Avant de rejoindre', line: 'Vérifiez quatre choses sur la carte, puis rejoignez avec votre code PIN.', points: [
        'Votre entrée est mise de côté quand vous rejoignez. Elle n’est prise qu’au départ du jeu.',
        'Le crédit de jeu paie d’abord, puis votre solde.',
        'Après un bon code PIN, vous pouvez rejoindre jusqu’à 5 jeux en 30 minutes sans le retaper.'] },
      { id: 'stages', nav: 'Du début à la fin', title: 'De l’inscription au résultat', points: [
        'Vous pouvez partir, et récupérer votre entrée, tant que le jeu n’affiche pas Démarrage.',
        'Trop peu de joueurs ? Il attend un peu plus. S’il en manque encore, il est annulé et chaque entrée est rendue.',
        'Un jeu complet démarre en 5 secondes environ.'] },
      { id: 'play', nav: 'Répondre', title: 'Pendant le jeu', line: 'Les questions arrivent une à la fois, et les choix apparaissent après un instant de lecture.', points: [
        'C’est notre horloge qui compte votre temps, pas celle de votre téléphone.',
        'Quand le temps est écoulé, la question est comptée comme manquée.',
        'Réseau perdu ? Rouvrez le jeu. Il reprend là où vous êtes, mais le temps continue.'] },
      { id: 'places', nav: 'Places', title: 'Comment les places sont décidées', points: [
        'Le plus de bonnes réponses passe devant.',
        'Le même nombre ? Celui qui a fini le premier, à notre horloge, est devant.',
        'Si personne ne choisit une seule réponse, personne ne gagne et chaque entrée est rendue.'] },
      { id: 'prizes', nav: 'Prix', title: 'Prix', line: 'Vous voyez chaque prix avant de rejoindre, et sur la page Gains.', points: [
        'Un contre un : le gagnant prend le plus grand prix, l’autre joueur en reçoit un plus petit.',
        'À plusieurs : les premières places gagnent des prix fixes. Le reste est partagé entre les suivants, davantage pour une meilleure place.',
        'Un prix est de l’argent, même quand le crédit de jeu a payé votre entrée.'] },
      { id: 'fair', nav: 'Jeu loyal', title: 'Jeu loyal', line: 'Quitter l’application, copier la question, partager les réponses ou jouer contre votre second compte, c’est tricher.', points: [
        'Si un jeu semble anormal, le prix attend que des personnes vérifient. Nous ne décidons jamais sur un seul signe.',
        'La plupart des vérifications durent moins de 72 heures. Si personne n’a décidé d’ici là, vous êtes payé.',
        'Retirer un prix demande l’accord de deux membres de notre équipe.'] },
      { id: 'wrong', nav: 'Un problème', title: 'En cas de problème', points: [
        'Une question ou une réponse fausse : signalez-la depuis le résultat. Nous la regardons et la corrigeons.',
        'Un jeu qui n’a pas pu démarrer : votre entrée revient toute seule.'] },
      { id: 'out', nav: 'Retirer', title: 'Retirer son argent', points: [
        'Seulement vers un compte bancaire ou mobile money à votre nom.',
        'Après la réinitialisation d’un code PIN oublié, les retraits attendent 24 heures pour vous protéger.',
        'Le crédit de jeu ne se retire pas. Ce que vous gagnez avec, si.'] },
    ],
  },
};

export default function Rules({ searchParams }: { searchParams: Promise<Partial<GuideParams>> }) {
  const view = useGuide(searchParams), copy = COPY[view.lang];
  return (
    <Guide view={view} header={copy.header} title={copy.title} line={copy.line} place="guide_rules" numbered
      sections={copy.sections.map((s) => ({ ...s, body: s.id === 'join' ? <PoolCardGuide lang={view.lang} /> : s.id === 'stages' ? <PoolStages lang={view.lang} /> : undefined }))} />
  );
}
