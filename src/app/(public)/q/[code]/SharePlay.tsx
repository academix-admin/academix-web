'use client';

import Seal from '@/components/Seal/Seal';
import { ShareRewardLine } from '@/lib/share/share-reward';
import { Avatar as PersonAvatar } from '@academix-admin/avatar';
import Link from 'next/link';
import { TextInput } from '@academix-admin/forms';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import KeyboardSafeFrame from '@/components/KeyboardSafeFrame/KeyboardSafeFrame';
import ShareQuestion from '@/components/ShareQuestion/ShareQuestion';
import { formatMs, nameOk, shareText } from '@/lib/share/share-rules';
import { quizUrl, type ShareBoard, type SharePresence, type ShareRow } from '@/lib/share/share-service';
import ShareComments from './ShareComments';
import type { Loaded } from '@/lib/stacks/share-stack';
import { useSharePlayModel } from './useSharePlayModel';
import styles from './SharePlay.module.css';

/**
 * A shared quiz about someone (/q/<code>, ACADEMIX_PLAN Part VIII §10, S3). Opens with no sign-up:
 * the quiz card and its live board; Play asks a guest for a name; questions one at a time against a
 * clock; then the score, the place, and "Sign up to keep your score" / "Make yours".
 */
export default function SharePlay({ code }: { code: string }) {
  const { t, lang } = useLanguage();
  const m = useSharePlayModel(code);
  const quiz = m.quiz.data;

  if (!quiz) {
    return (
      <KeyboardSafeFrame>
        <AuthShell showBack={false}>
          {m.quiz.loading ? (
            <p className={styles.muted} role="status">{t('share_loading')}</p>
          ) : (
            <div className={styles.center}>
              <h1 className={styles.title}>{t('share_err_not_found')}</h1>
              <Link className={authStyles.primary} href="/">{t('share_go_home')}</Link>
            </div>
          )}
        </AuthShell>
      </KeyboardSafeFrame>
    );
  }

  const owner = quiz.owner;
  const isOwner = quiz.me?.is_owner === true;

  return (
    <KeyboardSafeFrame>
      <AuthShell showBack={m.play.phase === 'name' || m.play.phase === 'review'} onBack={m.play.phase === 'name' ? m.cancelName : m.backToResult} busy={m.busy}>
        {m.play.phase === 'playing' && m.play.step ? (
          <ShareQuestion
            index={m.play.step.index}
            total={m.play.step.total}
            body={m.play.step.question.body}
            options={m.play.step.question.options}
            seconds={m.play.seconds}
            deadline={m.deadline}
            busy={m.busy}
            onAnswer={(id) => m.answer(id)}
          />
        ) : (
          <>
            <header className={styles.card}>
              <div className={styles.owner}>
                <Avatar name={owner?.names ?? '?'} image={owner?.image ?? null} size={44} />
                <div>
                  <p className={styles.ownerName}>{owner?.names} <Seal kind={owner?.seal} /></p>
                  <p className={styles.muted}>@{(owner?.username ?? '').replace(/^@/, '')}</p>
                </div>
              </div>
              <h1 className={styles.title}>{quiz.title}</h1>
              <ul className={styles.facts}>
                <li>{t('share_questions_count', { n: quiz.questions })}</li>
                <li>{t('share_seconds_each', { s: quiz.seconds })}</li>
                <li>{t('share_played_count', { n: quiz.plays })}</li>
              </ul>
            </header>

            {m.error && <p className={styles.error} role="alert">{t(m.error)}</p>}

            {(m.play.phase === 'card' || m.play.phase === 'result') && <ShareRewardLine code={code} t={t} lang={lang} refresh={m.play.phase === 'result' ? 1 : 0} />}

            {m.play.phase === 'card' && (
              <div className={styles.actions}>
                {isOwner ? (
                  <p className={styles.note}>{t('share_owner_note')}</p>
                ) : quiz.status === 'closed' ? (
                  <p className={styles.note}>{t('share_closed_note')}</p>
                ) : (
                  <button type="button" className={authStyles.primary} onClick={m.pressPlay} disabled={m.busy}>{t('share_play')}</button>
                )}
                <ShareButtons code={code} title={quiz.title} />
              </div>
            )}

            {m.play.phase === 'name' && (
              <form className={authStyles.form} onSubmit={(e) => { e.preventDefault(); void m.submitName(); }}>
                <TextInput
                  id="guestName"
                  name="guestName"
                  label={t('share_name_label')}
                  hint={t('share_name_hint')}
                  value={m.name}
                  onChange={(_, e) => { m.setName(e.target.value); m.clearError(); }}
                  autoComplete="nickname"
                  autoFocus
                  required
                  status={m.name && !nameOk(m.name) ? 'error' : 'default'}
                  helperText={t('share_name_help')}
                  classNames={authFieldClasses(m.name && !nameOk(m.name) ? 'error' : 'default')}
                />
                <button type="submit" className={authStyles.primary} disabled={!nameOk(m.name) || m.busy}>{t('share_start')}</button>
                <p className={styles.small}>{t('share_guest_note')}</p>
              </form>
            )}

            {m.play.phase === 'result' && m.play.result && (
              <section className={styles.result} aria-live="polite">
                <p className={styles.score}>{t('share_result_title', { c: m.play.result.correct, n: m.play.result.total })}</p>
                <p className={styles.muted}>
                  {t('share_result_rank', { rank: m.play.result.rank, players: Math.max(m.play.result.players, m.board.data?.players ?? 0) })}
                  {' '}{t('share_result_time', { t: formatMs(m.play.result.ms) })}
                </p>
                {m.play.guest ? (
                  <div className={styles.actions}>
                    <Link className={authStyles.primary} href="/signup">{t('share_keep_score')}</Link>
                    <p className={styles.small}>{t('share_keep_score_body')}</p>
                  </div>
                ) : (
                  <div className={styles.actions}>
                    <Link className={authStyles.primary} href="/main">{t('share_make_yours')}</Link>
                  </div>
                )}
                <ShareButtons code={code} title={quiz.title} />
                {quiz.status === 'closed' && (
                  <button type="button" className={authStyles.linkButton} onClick={m.openReview}>{t('share_see_answers')}</button>
                )}
              </section>
            )}

            {m.play.phase === 'review' && m.play.review && (
              <ol className={styles.review}>
                {m.play.review.map((q, i) => (
                  <li key={i}>
                    <p className={styles.reviewQ}>{q.body}</p>
                    <ul>
                      {q.options.map((o) => (
                        <li key={o.id} className={o.correct ? styles.right : o.id === q.chosen ? styles.wrong : undefined}>
                          {o.body}{o.id === q.chosen ? ` (${t('share_your_answer')})` : ''}
                        </li>
                      ))}
                    </ul>
                  </li>
                ))}
              </ol>
            )}

            <Board board={m.board} live={m.live} onRefresh={m.refresh} people={m.people} isOwner={isOwner} />
            <ShareComments code={code} comments={m.comments} onChanged={m.reloadComments} onMore={m.moreComments} />
            {m.play.phase !== 'result' && !isOwner && (
              <p className={styles.small}>
                {t('share_make_own_line')} <Link className={authStyles.linkButton} href="/signup">{t('share_make_yours')}</Link>
              </p>
            )}
          </>
        )}
      </AuthShell>
    </KeyboardSafeFrame>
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

function ShareButtons({ code, title }: { code: string; title: string }) {
  const { t } = useLanguage();
  const toast = useToast();
  const url = quizUrl(code);
  const share = async () => {
    if (navigator.share) {
      try { await navigator.share({ title, text: shareText(title, ''), url }); return; } catch { /* closed */ return; }
    }
    try {
      await navigator.clipboard.writeText(url);
      toast.show({ id: 'share-copied', tone: 'success', message: t('share_copied') });
    } catch { /* no clipboard */ }
  };
  return (
    <div className={styles.shareRow}>
      <button type="button" className={styles.shareButton} onClick={share}>{t('share_share')}</button>
      <a className={styles.shareButton} href={`https://wa.me/?text=${encodeURIComponent(shareText(title, url))}`} target="_blank" rel="noopener noreferrer">
        {t('share_whatsapp')}
      </a>
    </div>
  );
}
