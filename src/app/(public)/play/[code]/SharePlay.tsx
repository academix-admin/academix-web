'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { flushSync } from 'react-dom';
import Link from 'next/link';
import { Avatar as PersonAvatar } from '@academix-admin/avatar';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { TextInput } from '@academix-admin/forms';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { ShareRewardLine } from '@/lib/share/share-reward';
import { formatMs, nameOk } from '@/lib/share/share-rules';
import type { ShareBoard, SharePresence, ShareQuiz, ShareRow } from '@/lib/share/share-service';
import { sendQuiz } from '@/lib/feed/feed-share';
import type { Score } from '@/lib/share/score';
import { roundWords, styleKey } from '@/lib/feed/feed-rules';
import { topicScene } from '@/lib/feed/topic-scene';
import type { PublicFeed, PublicQuiz } from '@/lib/feed/public-feed';
import type { Loaded } from '@/lib/stacks/share-stack';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import DialogCancel from '@/components/DialogCancel';
import FeedScene, { hotOf } from '@/components/FeedScene/FeedScene';
import { CheckIcon, ChevronUpIcon, CloseIcon, CommentIcon, ForwardIcon, PlayIcon, SoundOffIcon, SoundOnIcon, TrophyIcon } from '@/components/Icons/Icons';
import Seal from '@/components/Seal/Seal';
import Burst from '@/app/(secondary)/main/quiz-stack/quiz-feed/burst';
import { Reveal, RoundBar, RoundCard, useQuizRound } from '@/app/(secondary)/main/quiz-stack/feed-play/quiz-round';
import { useSoundOn } from '@/app/(secondary)/main/quiz-stack/quiz-feed/use-feed-stage';
import { feedSound } from '@/lib/feed/feed-sound';
import feed from '@/app/(secondary)/main/quiz-stack/quiz-feed/quiz-feed.module.css';
import { Between } from '@/components/PlayStage/Moment';
import { shareDevice } from '@/lib/share/share-service';
import VisitorFeed from '../visitor-feed';
import look from '../visitor-feed.module.css';
import ShareComments from './ShareComments';
import { useSharePlayModel } from './useSharePlayModel';
import styles from './SharePlay.module.css';

/**
 * A shared quiz (/play/<code>; /q/<code> before 29 Dec 2026, which still forwards here, ACADEMIX_PLAN Part VIII §10 and Part XI). No sign-up: the quiz someone sent is the first screen, played
 * where it stands, and the next swipe is the feed. The board and the comments open over it. `read` came with the page, so it draws
 * at once; `dressed` is there when the quiz is also in the feed (its picture, its beat, its answers).
 */
export default function SharePlay({ code, read, dressed, first }: { code: string; read: ShareQuiz | null; dressed: PublicQuiz | null; first: Record<string, PublicFeed | null> }) {
  const { t, lang } = useLanguage();
  const toast = useToast();
  const { userData } = useUserData();
  const m = useSharePlayModel(code);
  const quiz = m.quiz.data ?? read;
  const scene = dressed?.card.scene ?? topicScene(quiz?.title), beat = dressed?.card.beat ?? 'words', hot = hotOf(scene);
  const [here, setHere] = useState(true), sound = useSoundOn();
  const how = dressed?.card.style;
  const r = useQuizRound({ m, answers: dressed?.answers ?? null, visible: here, style: how });
  const [told, setTold] = useState(false);
  const [sheetId, sheet, open] = useBottomController();
  const [what, setWhat] = useState<'board' | 'comments' | 'answers'>('board');
  const show = (w: typeof what) => { setWhat(w); m.setWatching(true); sheet.open(); };
  const close = useCallback(() => { m.setWatching(false); sheet.close(); }, [m.setWatching, sheet]);

  const result = !r.marked && (m.play.phase === 'result' || m.play.phase === 'review') ? m.play.result : null;
  const telling = Boolean(result) && !told && how === 'blind' && Object.keys(r.chosen).length > 0;
  const mine = quiz?.me?.is_owner === true, closed = quiz?.status === 'closed';

  // From a card's "Play all": they have already pressed Play, so this quiz's own Play screen is never shown.
  const went = useRef(false);
  const [going, setGoing] = useState(() => shareDevice.isGoing(code));
  useEffect(() => { if (going && (m.error || m.quiz.error || m.play.phase !== 'card' || mine || closed)) { shareDevice.go(null); setGoing(false); } }, [going, m.error, m.quiz.error, m.play.phase, mine, closed]);
  useEffect(() => {
    if (went.current || !m.quiz.data || m.play.phase !== 'card') return;
    if (new URLSearchParams(window.location.search).get('go') !== '1' || m.quiz.data.me?.attempt || mine || closed) return;
    went.current = true;
    void m.pressPlay();
  }, [m.quiz.data, m.play.phase, mine, closed, m.pressPlay]);

  const locked = going || Boolean(r.step) || m.play.phase === 'name';

  const send = async (words: string, score?: Score) => {
    if ((await sendQuiz({ code, words, username: userData?.usersUsername, score })) === 'copied') toast.show({ id: 'share-copied', tone: 'success', message: t('share_copied') });
  };
  const box = useRef<HTMLFormElement>(null);
  const play = async () => {
    await m.pressPlay();
    flushSync(() => {});
    box.current?.querySelector('input')?.focus();
  };

  const draw = (live: boolean, next: () => void) => {
    if (!quiz) {
      return m.quiz.loading ? <div className={feed.wait} role="status" aria-label={t('share_loading')}><i /><i /><i /></div> : (
        <div className={feed.card}><div className={feed.pic}><FeedScene scene="compass" live={live} flip /></div><div className={`${feed.end} ${look.lost}`}><h2>{t('share_err_not_found')}</h2><div><button type="button" className={look.big} onClick={next}>{t('fd_quizzes')}</button></div></div></div>
      );
    }
    const owner = quiz.owner;
    return (
      <div className={feed.card} style={{ ['--hot' as string]: hot }}>
        <div className={feed.pic}><FeedScene scene={scene} live={live} flip /></div>
        {locked && (
          <div className={feed.gameTop}>
            <div className={feed.gameHead}><b>{quiz.title}</b>
              <button type="button" className={feed.round} aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>{sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}</button>
              {m.play.phase === 'name' && <button type="button" className={feed.round} aria-label={t('fd_back')} onClick={m.cancelName}><CloseIcon size={26} /></button>}
            </div>
            <RoundBar m={m} r={r} total={quiz.questions} />
          </div>
        )}
        {r.step ? <div className={styles.over}><RoundCard m={m} r={r} hot={hot} /></div> : going ? <Between n={quiz.questions + 1} total={quiz.questions} />
          : telling ? <div className={styles.over}><div className={`${feed.card} ${feed.cardResult}`}><Reveal code={code} answers={dressed!.answers} chosen={r.chosen} onDone={() => setTold(true)} /></div></div> : (
          <div className={`${feed.body} ${m.play.phase === 'name' ? feed.solo : ''}`}>
            {result && result.correct === result.total && <Burst hot={hot} />}
            <div className={feed.words}>
              {m.error && <p className={look.error} role="alert">{t(m.error)}</p>}
              {m.play.phase === 'name' ? (
                <form ref={box} className={look.name} onSubmit={(e) => { e.preventDefault(); void m.submitName(); }}>
                  <h2 className={look.leadTitle}>{t('share_name_label')}</h2>
                  <TextInput
                    id="guestName" name="guestName" label={t('share_name_hint')} hint={t('share_name_help')} value={m.name}
                    onChange={(_, e) => { m.setName(e.target.value); m.clearError(); }} autoComplete="nickname" autoFocus required inputProps={{ enterKeyHint: 'go' }}
                    suffix={<button type="submit" className={authStyles.fieldAction} disabled={!nameOk(m.name) || m.busy}>{t('share_start')}</button>}
                    classNames={authFieldClasses('default')}
                  />
                  <p>{t('share_guest_note')}</p>
                </form>
              ) : result ? (
                <>
                  <p className={feed.score}>{result.correct}/{result.total}</p>
                  <h2 className={look.leadTitle}>{t(roundWords(result.correct, result.total))}</h2>
                  <ul className={look.facts}>
                    <li>{t('share_result_rank', { rank: result.rank, players: Math.max(result.players, m.board.data?.players ?? 0) })}</li>
                    <li>{formatMs(result.ms)}</li>
                    {dressed ? <li><button type="button" className={styles.factButton} onClick={() => show('answers')}>{t('share_see_answers')}</button></li>
                      : closed && <li><button type="button" className={styles.factButton} onClick={() => { void m.openReview(); show('answers'); }}>{t('share_see_answers')}</button></li>}
                  </ul>
                  <div className={look.reward}><ShareRewardLine code={code} t={t} lang={lang} refresh={1} /></div>
                  <button type="button" className={look.big} onClick={() => void send(t('fd_dare_words', { n: String(result.correct), total: String(result.total), title: quiz.title }), { n: result.correct, total: result.total })}><ForwardIcon size={22} />{t('fd_dare')}</button>
                  {m.play.guest && <Link className={`${feed.quiet} ${styles.keep}`} href="/signup">{t('share_keep_score')}</Link>}
                </>
              ) : (
                <>
                  <div className={feed.who}>
                    <span className={feed.maker}><PersonAvatar src={owner?.image ?? null} name={owner?.names ?? '?'} size={40} alt="" ring /><span>{owner?.names}</span><Seal kind={owner?.seal} size={20} /></span>
                  </div>
                  {!mine && <p className={look.leadSay}>{t('pf_dare', { name: (owner?.names ?? '').split(' ')[0] })}</p>}
                  <h1 className={`${look.leadTitle} ${quiz.title.length > 60 ? look.leadLong : ''}`}>{quiz.title}</h1>
                  <ul className={look.facts}>
                    <li>{t(quiz.questions === 1 ? 'fd_question' : 'fd_questions', { n: quiz.questions })}</li>
                    <li>{t('share_seconds_each', { s: quiz.seconds })}</li>
                    {quiz.plays > 0 && <li>{t('share_played_count', { n: quiz.plays })}</li>}
                  </ul>
                  {styleKey(how) && <p className={look.soft}>{t(styleKey(how)!, { n: quiz.questions })}</p>}
                  <div className={look.reward}><ShareRewardLine code={code} t={t} lang={lang} /></div>
                  {mine ? <><p className={look.soft}>{t('share_owner_note')}</p><button type="button" className={look.big} onClick={() => void send(t('fd_share_words', { title: quiz.title }))}><ForwardIcon size={22} />{t('share_share')}</button></>
                    : closed ? <p className={look.soft}>{t('share_closed_note')}</p>
                    : <button type="button" className={look.big} disabled={m.busy} onClick={() => void play()}><PlayIcon size={26} />{t('share_play')}</button>}
                </>
              )}
              {m.play.phase !== 'name' && <button type="button" className={look.more} onClick={next}><ChevronUpIcon size={22} />{t('pf_more')}</button>}
            </div>
            {m.play.phase !== 'name' && (
              <div className={feed.rail}>
                <button type="button" onClick={() => show('board')}><TrophyIcon size={29} /><span>{t('pf_board')}</span></button>
                <button type="button" onClick={() => show('comments')}><CommentIcon size={27} label={t('share_comments_title')} /><span>{m.comments.data ? m.comments.data.rows.length + (m.comments.data.more ? '+' : '') : ''}</span></button>
                <button type="button" onClick={() => void send(t('fd_share_words', { title: quiz.title }))}><ForwardIcon size={30} /><span>{t('fd_share')}</span></button>
              </div>
            )}
          </div>
        )}
      </div>
    );
  };
  // The feed below never shows the quiz they already have in front of them.
  const below = useMemo(() => Object.fromEntries(Object.entries(first).map(([k, f]) => [k, f && { ...f, cards: f.cards.filter((c) => c.code !== code) }])), [first, code]);

  return (
    <>
      <VisitorFeed first={below} place={code} lead={{ code, scene, beat, locked, draw, onHere: setHere }} />
      <BottomViewer
        id={sheetId} isOpen={open} onClose={close}
        cancelButton={{ position: 'right', onClick: close, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '560px', maxHeight: '85dvh' }}
        closeThreshold={0.2} zIndex={1000}
      >
        {open && (
          <div className={feed.sheet}>
            {what === 'board' ? <Board board={m.board} live={m.live} onRefresh={m.refresh} people={m.people} isOwner={mine} />
              : what === 'comments' ? <ShareComments code={code} comments={m.comments} onChanged={m.reloadComments} onMore={m.moreComments} />
              : <Answers dressed={dressed} m={m} />}
          </div>
        )}
      </BottomViewer>
    </>
  );
}

/** What was right: known at once for a quiz in the feed, once it closes for a challenge between friends. */
function Answers({ dressed, m }: { dressed: PublicQuiz | null; m: ReturnType<typeof useSharePlayModel> }) {
  const { t } = useLanguage();
  const rows = dressed ? dressed.answers.map((a) => ({ body: a.body, right: a.words, note: a.note, yours: null as string | null }))
    : m.play.review?.map((q) => ({ body: q.body, right: q.options.find((o) => o.correct)?.body ?? '', note: null, yours: q.options.find((o) => o.id === q.chosen && !o.correct)?.body ?? null }));
  return (
    <>
      <h2>{t('fd_answers')}</h2>
      {!rows ? <p role="status">{t(m.error ?? 'share_loading')}</p> : (
        <ol className={styles.answers}>
          {rows.map((a, i) => (
            <li key={i}><span>{a.body}</span><b><CheckIcon size={18} />{a.right}</b>{a.yours && <s>{a.yours}</s>}{a.note && <small>{a.note}</small>}</li>
          ))}
        </ol>
      )}
    </>
  );
}

function Board({ board, live, onRefresh, people, isOwner }: { board: Loaded<ShareBoard>; live: boolean; onRefresh: () => void; people: SharePresence[]; isOwner: boolean }) {
  const { t } = useLanguage();
  const rows = board.data?.rows ?? [];
  // "Playing now" (share loop S4): presence on the quiz's channel; nothing stored.
  const playing = people.filter((p) => p.playing && p.name).map((p) => p.name as string);
  const shown = playing.slice(0, 3).join(', ') + (playing.length > 3 ? ` +${playing.length - 3}` : '');
  return (
    <section className={styles.board} aria-labelledby="share-board">
      <div className={styles.boardTop}>
        <h2 id="share-board" className={styles.boardTitle}>{t('share_board_title')}</h2>
        {live ? (
          <span className={styles.live}><i aria-hidden="true" />{t('share_live')}</span>
        ) : (
          <button type="button" className={styles.paused} onClick={onRefresh}>{t('share_live_paused')}. {t('share_refresh')}</button>
        )}
      </div>
      {live && people.length > 0 && (
        <p className={styles.presence} aria-live="polite">
          <span>{t('share_here', { n: people.length })}</span>
          {playing.length > 0 && <span className={styles.playingNow}>{t('share_playing_now', { names: shown })}</span>}
        </p>
      )}
      {rows.length === 0 ? (
        <p className={styles.muted}>{board.loading ? t('share_loading') : t(isOwner ? 'share_board_empty_owner' : 'share_board_empty')}</p>
      ) : (
        <ol className={styles.rows}>
          {rows.map((r) => <Row key={`${r.rank}-${r.name}`} r={r} />)}
        </ol>
      )}
      {board.data?.me && !rows.some((r) => r.is_me) && (
        <p className={styles.small}>{t('share_your_place', { rank: board.data.me.rank })}</p>
      )}
    </section>
  );
}

function Row({ r }: { r: ShareRow }) {
  const { t } = useLanguage();
  return (
    <li className={r.is_me ? `${styles.row} ${styles.me}` : styles.row}>
      <span className={styles.rank}>{r.rank}</span>
      <Avatar name={r.name} image={r.image} size={32} />
      <span className={styles.rowName}>{r.name}{r.is_me ? ` (${t('share_you')})` : ''}</span>
      <span className={styles.rowScore}>{r.correct}/{r.total}</span>
      <span className={styles.rowTime}>{formatMs(r.ms)}</span>
    </li>
  );
}

function Avatar({ name, image, size }: { name: string; image: string | null; size: number }) {
  return <PersonAvatar src={image} name={name} size={size} alt="" />;
}
