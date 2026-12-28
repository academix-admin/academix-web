import { describe, expect, it } from 'vitest';
import { ago } from '@/lib/ago';
import { deviceKind, deviceName, isUnused } from './device-words';

const d = (user_agent: string | null, device_name: string | null = null, platform: string | null = null) => ({ user_agent, device_name, platform });
const now = Date.parse('2026-12-28T10:00:00Z');

describe('what a device is called', () => {
  it('its own name first, then what it said it was', () => {
    expect(deviceName(d('Mozilla Chrome/1 Windows', 'Pixel 8'), '?')).toBe('Pixel 8');
    expect(deviceName(d('Mozilla/5.0 (Windows NT 10.0) Chrome/1 Safari/1'), '?')).toBe('Chrome, Windows');
    expect(deviceName(d('Mozilla/5.0 (Windows NT 10.0) Chrome/1 Safari/1 OPR/9'), '?')).toBe('Opera, Windows');
    expect(deviceName(d('Mozilla/5.0 (iPhone; Mac OS X) CriOS/1 Safari/1'), '?')).toBe('Chrome, iOS');
    expect(deviceName(d(null), 'A device')).toBe('A device');
    expect(deviceName(d('curl/8'), 'A device')).toBe('A device');
  });
  it('a phone or a computer', () => {
    expect(deviceKind(d('Dart/3.9'))).toBe('phone');
    expect(deviceKind(d('Windows NT Chrome/1'))).toBe('computer');
    expect(deviceKind(d(null, null, 'android'))).toBe('phone');
  });
});

describe('when it was used', () => {
  it('a month is too long', () => {
    expect(isUnused('2026-11-20T10:00:00Z', now)).toBe(true);
    expect(isUnused('2026-12-01T10:00:00Z', now)).toBe(false);
  });
  it('in words, in both languages', () => {
    expect(ago('2026-12-28T09:59:50Z', 'en', now)).toBe('now');
    expect(ago('2026-12-28T07:00:00Z', 'en', now)).toBe('3 hours ago');
    expect(ago('2026-10-01T10:00:00Z', 'fr', now)).toBe('il y a 3 mois');
  });
});
