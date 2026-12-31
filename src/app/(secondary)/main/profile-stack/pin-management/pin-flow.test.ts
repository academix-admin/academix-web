import { describe, expect, it } from 'vitest';
import { anotherPin, backPin, forgotPin, pinAnswered, pinAsks, pinRefusal, refusedPin, savedPin, startPin, typePin, type PinFlow } from './pin-flow';

const type = (f: PinFlow, ...pins: string[]) => pins.reduce<{ flow: PinFlow; save: boolean }>((r, p) => typePin(r.flow, p), { flow: f, save: false });

describe('setting a PIN', () => {
  it('asks for the one in use, a new one, and the new one again, then saves', () => {
    const f = startPin(false);
    expect(pinAsks(f)).toEqual(['current', 'new', 'again']);
    expect(typePin(f, '48291').flow.at).toBe('current');
    const r = type(f, '482917', '730164', '730164');
    expect(r).toMatchObject({ save: true, flow: { current: '482917', next: '730164' } });
    expect(savedPin(r.flow)).toEqual({ ...startPin(false), at: 'done' });
  });
  it('a first PIN asks for no old one', () => {
    expect(pinAsks(startPin(true))).toEqual(['new', 'again']);
    expect(type(startPin(true), '730164', '730164').save).toBe(true);
  });
  it('stops at what is wrong with a PIN, before the server is asked', () => {
    expect(type(startPin(true), '123456').flow).toMatchObject({ at: 'new', typed: '', trouble: { kind: 'weak' } });
    expect(type(startPin(false), '482917', '482917').flow).toMatchObject({ at: 'new', trouble: { kind: 'same' } });
    expect(type(startPin(true), '730164', '730165')).toMatchObject({ save: false, flow: { at: 'again', next: '730164', trouble: { kind: 'differ' } } });
    expect(typePin(type(startPin(true), '123456').flow, '7').flow.trouble).toBeNull();
  });
  it('a wrong PIN is asked for again, and the new one is kept', () => {
    const ready = type(startPin(false), '111222', '730164', '730164').flow;
    const again = refusedPin(ready, { kind: 'wrong', left: 4 });
    expect(again).toMatchObject({ at: 'current', current: '', next: '730164', typed: '' });
    expect(typePin(again, '482917')).toMatchObject({ save: true, flow: { current: '482917' } });
    expect(typePin(again, '730164')).toMatchObject({ save: false, flow: { at: 'new', trouble: { kind: 'same' } } });
  });
  it('a dead network keeps everything for Try again; a PIN already set is asked for', () => {
    const ready = type(startPin(true), '730164', '730164').flow;
    expect(refusedPin(ready, { kind: 'failed' })).toMatchObject({ at: 'again', typed: '730164', next: '730164' });
    expect(refusedPin(ready, { kind: 'exists' })).toMatchObject({ at: 'current', isNew: false, next: '730164' });
  });
  it('goes one question back, then leaves', () => {
    const again = type(startPin(false), '482917', '730164').flow;
    const next = backPin(again)!;
    expect(next).toEqual(anotherPin(again));
    expect(next).toMatchObject({ at: 'new', next: '' });
    expect(backPin(next)).toMatchObject({ at: 'current', current: '' });
    expect(backPin(backPin(next)!)).toBeNull();
    expect(backPin(startPin(true))).toBeNull();
  });
  it('a forgotten one asks only for the new one, and keeps when withdrawals open again', () => {
    expect(pinAsks(forgotPin())).toEqual(['new', 'again']);
    const ready = type(forgotPin(), '730164', '730164');
    expect(ready).toMatchObject({ save: true, flow: { forgot: true, current: '', next: '730164' } });
    expect(savedPin(ready.flow, '2026-12-28T14:20:00Z')).toMatchObject({ at: 'done', next: '', hold: '2026-12-28T14:20:00Z' });
    expect(refusedPin(ready.flow, { kind: 'code' })).toMatchObject({ at: 'again', next: '730164', trouble: { kind: 'code' } });
    expect(backPin(type(forgotPin(), '730164').flow)).toMatchObject({ at: 'new', forgot: true });
    expect(backPin(forgotPin())).toEqual(startPin(false));
  });
  it('reads every answer of the PIN service', () => {
    const until = '2026-12-27T14:32:00Z';
    expect(pinAnswered({ success: false, attempts_left: 4, locked_until: null }) && pinAnswered({ success: false, locked_until: until }) && pinAnswered({ success: true })).toBe(true);
    for (const gateway of [{ message: 'Unauthorized' }, { Message: 'User is not authorized' }, {}, null, 'x']) expect(pinAnswered(gateway)).toBe(false);
    expect(pinRefusal(401, { success: false, attempts_left: 3, locked_until: null })).toEqual({ kind: 'wrong', left: 3 });
    expect(pinRefusal(401, { attempts_left: 0, locked_until: until })).toEqual({ kind: 'locked', until });
    expect(pinRefusal(403, { locked_until: until })).toEqual({ kind: 'locked', until });
    expect(pinRefusal(400, { code: 'PIN_WEAK' })).toEqual({ kind: 'weak' });
    expect(pinRefusal(409, { code: 'PIN_EXISTS' })).toEqual({ kind: 'exists' });
    expect(pinRefusal(401, { code: 'AX_SESSION_REVOKED' })).toEqual({ kind: 'session' });
    expect(pinRefusal(403, { code: 'PIN_NEEDS_CODE' })).toEqual({ kind: 'code' });
    expect(pinRefusal(404, null)).toEqual({ kind: 'failed' });
  });
});
