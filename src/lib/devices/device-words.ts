/**
 * What a place is called: the name the app or browser gave itself, else read from what it said it was (its user agent). iOS browsers all
 * say "Safari" too, so they are looked for first. `kind` picks the picture. The app's DeviceSession says the same.
 */
export type DeviceKind = 'phone' | 'computer';
const find = (ua: string, list: [RegExp, string][]) => list.find(([re]) => re.test(ua))?.[1] ?? '';

export function deviceName(d: { device_name: string | null; user_agent: string | null }, unknown: string): string {
  if (d.device_name) return d.device_name;
  const ua = d.user_agent;
  if (!ua) return unknown;
  const os = find(ua, [[/iPhone|iPad|iPod/i, 'iOS'], [/Android/i, 'Android'], [/Windows/i, 'Windows'], [/CrOS/i, 'ChromeOS'], [/Mac OS X|Macintosh/i, 'macOS'], [/Linux/i, 'Linux']]);
  const by = find(ua, [[/EdgiOS|EdgA|Edg\//i, 'Edge'], [/OPiOS|OPR\/|Opera/i, 'Opera'], [/CriOS|Chrome\//i, 'Chrome'], [/FxiOS|Firefox\//i, 'Firefox'], [/Safari\//i, 'Safari'], [/Dart\/|okhttp|CFNetwork/i, 'Academix']]);
  return [by, os].filter(Boolean).join(', ') || unknown;
}
export const deviceKind = (d: { user_agent: string | null; platform: string | null }): DeviceKind =>
  /iPhone|iPod|Android|Mobile|Dart\/|okhttp|CFNetwork/i.test(d.user_agent ?? '') || /android|ios/i.test(d.platform ?? '') ? 'phone' : 'computer';

/** Not used for this long is worth ending; the server's end_unused_devices uses the same. */
export const UNUSED_DAYS = 30;
export const isUnused = (usedAt: string, now = Date.now()) => new Date(usedAt).getTime() < now - UNUSED_DAYS * 86400e3;
