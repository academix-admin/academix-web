import { describe, expect, it } from 'vitest';
import { backPassword, nextPassword, passwordRefusal, refusedPassword, savedPassword, startPassword, typePassword } from './password-flow';

// The app's password_flow_test.dart asks the same.
const GOOD = 'Ada-2027x';
const typed = (p: string) => typePassword(startPassword(), p);

describe('setting a password', () => {
  it('asks for it, then again, then saves', () => {
    const again = nextPassword(typed(GOOD), false);
    expect([again.save, again.flow.at]).toEqual([false, 'again']);
    const saves = nextPassword(typePassword(again.flow, GOOD), false);
    expect([saves.save, saves.flow.password]).toEqual([true, GOOD]);
    expect(savedPassword()).toEqual({ at: 'done', password: '', again: '', trouble: null });
  });
  it('is not asked again when it was showing', () => expect(nextPassword(typed(GOOD), true).save).toBe(true));
  it('stops at what is wrong before the server is asked', () => {
    expect(nextPassword(typed('short'), true)).toMatchObject({ save: false, flow: { at: 'new', password: 'short', trouble: 'rules' } });
    const again = nextPassword(typed(GOOD), false).flow, differ = nextPassword(typePassword(again, 'Ada-2027y'), false);
    expect(differ).toMatchObject({ save: false, flow: { at: 'again', password: GOOD, again: '', trouble: 'differ' } });
    expect(typePassword(differ.flow, 'A').trouble).toBeNull();
  });
  it('goes back one question, then leaves', () => {
    const f = nextPassword(typed(GOOD), false).flow;
    expect(backPassword(f)).toMatchObject({ at: 'new', password: GOOD });
    expect(backPassword(startPassword())).toBeNull();
  });
  it('says what each refusal means, and keeps what was typed unless that is what is wrong', () => {
    expect(['same_password', 'weak_password', 'reauthentication_needed', 'session_not_found', 'over_request_rate_limit', undefined].map(passwordRefusal)).toEqual(['same', 'weak', 'code', 'code', 'failed', 'failed']);
    const f = typePassword(nextPassword(typed(GOOD), false).flow, GOOD);
    expect(refusedPassword(f, 'same')).toEqual({ at: 'new', password: '', again: '', trouble: 'same' });
    expect(nextPassword(refusedPassword(f, 'failed'), false).save).toBe(true);
  });
});
