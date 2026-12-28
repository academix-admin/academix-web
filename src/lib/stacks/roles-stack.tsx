import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { roleChanged } from '@/lib/stacks/effects';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ensureSession } from '@/utils/checkers';
import { roleName } from '@/utils/roleLadder';
import { UserData } from '@/models/user-data';
import type { LadderRole, RoleLadder } from '@/lib/roles/role-next';

/**
 * The role ladder (`get_role_ladder`): the caller comes from the sign-in, and the server says what is met and who may ask. The key names
 * the language, because the names come in it. `roleChanged` in effects.ts asks for it again.
 */
export type ClaimSaid = 'granted' | 'requested' | 'changed' | 'unavailable' | 'failed';
type RolesState = { ladder: RoleLadder | null; failed: boolean };
const SCOPE = 'secondary_flow';

export function useRoleLadder(lang: string) {
  const { t } = useLanguage();
  const key = `role_ladder:${lang}`;
  const [state, demand, set] = useDemandState<RolesState>({ ladder: null, failed: false }, { key, scope: SCOPE, persist: true });
  const { userData$ } = useUserData();

  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('get_role_ladder', { p_locale: lang });
      if (error || !data) { set({ ...get(), failed: true }); return; }
      const ladder = data as RoleLadder;
      set({ ladder: { ...ladder, roles: (ladder.roles ?? []).map((r) => ({ ...r, role_rules: r.role_rules ?? [] })) }, failed: false }, { override: true });
    });
  }, [demand, lang]);
  useEffect(() => { load(); }, [load]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load]);

  /** Take a role, or ask for it to be checked. The server decides again; the list is read again whatever it says. */
  const claim = useCallback(async (role: LadderRole): Promise<ClaimSaid> => {
    try {
      if (!(await ensureSession())) return 'failed';
      const { data, error } = await supabaseBrowser.rpc('claim_role', { p_roles_id: role.roles_id, p_locale: lang });
      if (error) return 'failed';
      const said = (data as { status?: string } | null)?.status;
      if (said === 'RoleClaim.granted') {
        // Shown at once: the role they took is the one they have.
        set((p) => (p.ladder ? { ...p, ladder: { ...p.ladder, current_roles_id: role.roles_id, current_role_active: true, roles: p.ladder.roles.map((r) => ({ ...r, role_is_current: r.roles_id === role.roles_id, role_eligible: r.roles_id !== role.roles_id && r.role_eligible })) } } : p));
        const { data: record } = await supabaseBrowser.rpc('get_user_record', { p_locale: lang });
        if (record) userData$.set(new UserData(record));
        roleChanged();   // asks for this ladder again too
      } else reload();
      return said === 'RoleClaim.granted' ? 'granted' : said === 'RoleClaim.requested' || said === 'RoleClaim.pending' ? 'requested' : said === 'RoleClaim.not_eligible' ? 'changed' : 'unavailable';
    } catch { return 'failed'; }
  }, [lang, reload, set, userData$]);

  // Named as every other page names them, in the language on screen.
  const ladder = state.ladder && { ...state.ladder, roles: state.ladder.roles.map((r) => ({ ...r, roles_identity: roleName(r.roles_checker, t, lang) })) };
  return { ...state, ladder, reload, claim };
}
