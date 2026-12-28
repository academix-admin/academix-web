'use client';

import { useEffect, useMemo, useState } from 'react';
import { TextInput } from '@academix-admin/forms';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import ErrorView from '@/components/ErrorView/ErrorView';
import Guide, { useGuide, type GuideParams } from '@/components/Guide/Guide';
import tool from '@/components/Guide/tool.module.css';
import PageLoading from '@/components/Skeleton/PageLoading';
import { useLanguage } from '@/context/LanguageContext';
import { perQuestion, prizeEnds, prizes, type PayoutMode } from '@/lib/payout/payout-math';
import { publicList } from '@/lib/public-lists';
import { roleName } from '@/utils/roleLadder';

const MAKERS = ['creator', 'reviewer', 'academix_creator', 'academix_reviewer', 'teacher', 'parent', 'academic_institution', 'organization', 'celebrity'];
const CHECKS = ['reviewer', 'academix_reviewer'];

/**
 * What a game pays (rewritten 28 Dec 2026): pick a game, say how many play, and see what every place wins and what the people who wrote and
 * checked the questions earn. The games and their prizes come from the server; the sums are payout-math's, which follow it.
 */
export default function Payout({ searchParams }: { searchParams: Promise<Partial<GuideParams>> }) {
  const view = useGuide(searchParams), { t } = useLanguage();
  return (
    <Guide view={view} header={t('payout_text')} title={t('po_title')} line={t('po_line')} place="guide_payout">
      <Games challenge={view.challengeId} />
    </Guide>
  );
}

function Games({ challenge }: { challenge: string | null }) {
  const { t, lang } = useLanguage();
  const [modes, setModes] = useState<PayoutMode[] | null>(null), [failed, setFailed] = useState(false), [tries, setTries] = useState(0);
  const [mode, setMode] = useState<string | null>(null), [game, setGame] = useState<string | null>(null);
  const [typed, setTyped] = useState<number | null>(null), [place, setPlace] = useState('');
  useEffect(() => {
    let here = true;
    setFailed(false);
    void publicList<PayoutMode[]>('payouts', { l: lang, challenge }).then(({ data, error }) => { if (!here) return; if (error || !data?.length) setFailed(true); else setModes(data); });
    return () => { here = false; };
  }, [lang, challenge, tries]);

  const at = modes?.find((m) => m.game_mode_id === mode) ?? modes?.find((m) => m.game_mode_checker === 'GameMode.1v1') ?? modes?.[0];
  const g = at?.challenge_options.find((x) => x.challenge_identity === game) ?? at?.challenge_options[0], duel = at?.game_mode_checker === 'GameMode.1v1';
  const least = g?.challenge_min_participants ?? 2, most = g?.challenge_max_participants ?? 2;
  const players = duel ? 2 : Math.min(most, Math.max(least, typed ?? Math.min(most, Math.max(least, 20))));
  const all = useMemo(() => (g ? prizes(g, players, duel) : []), [g, players, duel]);
  if (!modes || !at || !g) return failed ? <ErrorView text={t('po_failed')} buttonText={t('try_again')} onButtonClick={() => setTries(tries + 1)} /> : <PageLoading rows={5} onRetry={() => setTries(tries + 1)} />;

  const n = (x: number) => x.toLocaleString(lang, { maximumFractionDigits: 0 }), small = (x: number) => x.toLocaleString(lang, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const { first, second, third } = prizeEnds(players, least);
  const range = (from: number, to: number) => (from === to ? t('po_place', { n: n(from) }) : t('po_places', { from: n(from), to: n(to) }));
  const each = (from: number, to: number) => (from === to ? n(all[from - 1]) : t('po_each', { n: n(all[from - 1]) }));
  // The first three each on their own; then the rest in stretches, from their best to their least.
  const down = (from: number, to: number): [string, string] => [range(from, to), from === to ? n(all[from - 1]) : t('po_down', { high: n(all[from - 1]), low: n(all[to - 1]) })];
  const climbs = [[4, 10], [11, 50], [51, 200], [201, 1000]].filter(([a]) => a < players).map(([a, b]) => down(a, Math.min(b, players - 1)));
  const rows: [string, string][] = duel
    ? [[t('po_winner'), n(all[0])], [t('po_other'), n(all[1])]]
    : g.challenge_ladder != null ? [...[1, 2, 3].filter((i) => i < players).map((i) => [range(i, i), n(all[i - 1])] as [string, string]), ...climbs, [t('po_last'), n(all[players - 1])]]
    : [[range(1, first), each(1, first)], ...(second > first ? [[range(first + 1, second), each(first + 1, second)] as [string, string]] : []), ...(third > second ? [[range(second + 1, third), each(second + 1, third)] as [string, string]] : []),
       ...(players > third ? [[range(third + 1, players), third + 1 === players ? n(all[third]) : t('po_down', { high: n(all[third]), low: n(all[players - 1]) })] as [string, string]] : [])];
  const mine = Number(place), won = mine >= 1 && mine <= players ? all[mine - 1] : null;

  return (
    <div className={tool.tool}>
      {modes.length > 1 && (
        <div className={tool.switch} role="tablist" aria-label={t('po_kind')}>
          {modes.map((m) => <button key={m.game_mode_id} type="button" role="tab" aria-selected={m === at} onClick={() => { setMode(m.game_mode_id); setGame(null); setTyped(null); setPlace(''); }}>{t(m.game_mode_checker === 'GameMode.1v1' ? 'po_duel' : 'po_many')}</button>)}
        </div>
      )}
      <div className={tool.picks} role="group" aria-label={t('po_entry')}>
        {at.challenge_options.map((x) => (
          <button key={x.challenge_identity} type="button" aria-pressed={x === g} onClick={() => { setGame(x.challenge_identity); setTyped(null); setPlace(''); }}>
            <b><CurrencySymbol size={17} />{n(x.challenge_price)}</b><small>{x.challenge_identity}</small><small>{t('po_questions', { n: x.challenge_question_count })}</small>
          </button>
        ))}
      </div>
      {!duel && (
        <div className={tool.players}>
          <label htmlFor="po-players">{t('po_players')}<output htmlFor="po-players">{n(players)}</output></label>
          <input id="po-players" type="range" min={least} max={most} value={players} onChange={(e) => setTyped(Number(e.target.value))} />
        </div>
      )}
      {!duel && g.challenge_ladder != null && <p>{t('po_grows')}</p>}
      <ul className={tool.board} aria-label={t('po_board')}>
        {rows.map(([who, what], i) => <li key={who}><span>{who}</span><b><CurrencySymbol size={i ? 18 : 28} />{what}</b></li>)}
      </ul>
      {!duel && players > third && <>
        <TextInput id="po-place" name="po-place" aria-label={t('po_yours')} hint={t('po_eg', { n: n(third + 1) })} value={place} onChange={(v) => setPlace(v.replace(/\D/g, '').slice(0, 4))} inputMode="numeric" autoComplete="off"
          classNames={{ root: tool.boxRoot, field: tool.box, input: tool.input, prefix: tool.prefix }} prefix={<span>{t('po_yours')}</span>} />
        <p className={tool.said} role="status">{!place ? '' : won === null ? t('po_no_place', { n: n(players) }) : t('po_wins', { n: n(won) })}</p>
      </>}
      <h2>{t('po_makers')}</h2>
      <p>{t('po_makers_note')}</p>
      <ul className={tool.list}>
        {MAKERS.map((r) => <li key={r}><div><span className={tool.words}><b>{roleName(`Roles.${r}`, t, lang)}</b><small>{t(CHECKS.includes(r) ? 'po_checked' : 'po_wrote')}</small></span><strong>{small(perQuestion(g, players, duel, `Roles.${r}`, !CHECKS.includes(r)))}</strong></div></li>)}
      </ul>
      <p>{t('po_translated')}</p>
    </div>
  );
}
