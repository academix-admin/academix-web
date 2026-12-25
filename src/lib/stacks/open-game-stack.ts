import { useCallback } from 'react';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { readActiveGame, readGame } from '@/lib/play/game-service';

/**
 * One game opened by its id (ACADEMIX_PLAN Part X, row 2): the page it is shown on reads it itself, so it
 * survives a reload and opens from anywhere. A page that already has the game (a list) hands it over with
 * `seed`, and nothing is read. Memory only: a game changes by the second, so it is never carried over.
 */
export type OpenGame = { status: 'loading' | 'ready' | 'gone' | 'error'; quiz: UserDisplayQuizTopicModel | null };

const SCOPE = 'secondary_flow';

export function useOpenGame(poolsId: string, lang: string) {
  const key = `open-game:${poolsId}`;
  const [game, demand, set] = useDemandState<OpenGame>({ status: 'loading', quiz: null }, { key, scope: SCOPE, persist: false, deps: [key, lang] });

  const load = useCallback((mine: boolean) => {
    demand(async ({ get, set: put }) => {
      if (get()?.quiz) return;
      if (mine) {
        const active = await readActiveGame(lang);
        if (active.ok && active.value?.pools_details?.pools_id === poolsId) {
          put({ status: 'ready', quiz: new UserDisplayQuizTopicModel(active.value) });
          return;
        }
      }
      const read = await readGame(poolsId, lang);
      if (get()?.quiz) return; // handed over meanwhile
      if (!read.ok) put({ status: 'error', quiz: null });
      else put(read.value ? { status: 'ready', quiz: new UserDisplayQuizTopicModel(read.value) } : { status: 'gone', quiz: null });
    });
  }, [demand, lang, poolsId]);

  const retry = useCallback((mine: boolean) => {
    set({ status: 'loading', quiz: null });
    StateStack.core.resetDemand(SCOPE, key);
    load(mine);
  }, [set, key, load]);

  const seed = useCallback((quiz: UserDisplayQuizTopicModel) => set({ status: 'ready', quiz }), [set]);
  return { game, load, retry, seed };
}
