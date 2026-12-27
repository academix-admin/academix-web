'use client';

import { useCallback, useEffect } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useObject } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { keepHeld } from '@/lib/stacks/effects';
import type { UserQuizCreatorCategoryModel } from '@/models/user-quiz-creator-category-model';
import type { Audience } from '../creator-add-topic/topic-rules';

export type CreatorCategory = Audience & { name: string; image: string | null };

/** One category for the pages under it: its name and picture as they came with the tap, all of it from the database. */
export function useCategory(categoryId: string | undefined) {
  const { lang } = useLanguage();
  const { userData } = useUserData();
  const provided = useObject<UserQuizCreatorCategoryModel>('creatorCategory', { global: true, scope: 'creator' });
  const given = provided.isProvided ? provided.getter() : null;
  const [held, demand] = useDemandState<CreatorCategory | 'failed' | null>(null, { key: `creatorCategory:${categoryId ?? 'none'}:${lang}`, scope: 'secondary_flow', deps: [categoryId, lang] });
  const load = useCallback(() => {
    if (!categoryId) return;
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('get_category_by_id', { p_locale: lang, p_category_id: categoryId });
      const r = Array.isArray(data) ? data[0] : data;
      if (error || !r) { set(keepHeld(get())); return; }
      set({ name: r.topic_category_identity ?? '', image: r.topic_category_image ?? null, age: r.age_control ?? [], country: r.country_control ?? [], language: r.language_control ?? [], gender: r.gender_control ?? [] }, { override: true });
    });
  }, [categoryId, demand, lang]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  const category = held !== 'failed' ? held : null;
  const shown = category ?? (given && given.topicCategoryId === categoryId ? { name: given.topicCategoryIdentity, image: given.topicCategoryImageUrl } : null);
  return { category, shown, failed: held === 'failed', load };
}
