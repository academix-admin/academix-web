import { readBeat } from '@/lib/pictures/looks';

/**
 * The feed's sound, made on the phone and not recorded: nothing to download or license. Twelve grooves of four layers, each in six
 * tunes and keys and three speeds (a beat's code, `music-0c`, says which: src/lib/pictures/looks.ts); every
 * right answer in a row brings in one more. The app makes the same beats from the same patterns (feed_beats.dart).
 * A browser only lets sound start from a tap, so `init` runs on the first one. Off is remembered on this device.
 */
type Beat = { bpm: number; k: string; c: string; s: string; b: string; n: number[]; ch: number[] };
export const SONGS: Record<string, Beat> = {
  football: { bpm: 112, k: 'x..x..x.x..x....', c: '....x.......x...', s: 'xxxxxxxxxxxxxxxx', b: 'x..x....x..x..x.', n: [45, 45, 41, 43], ch: [0, 3, 7] },
  music: { bpm: 113, k: 'x...x...x...x...', c: '....x.......x..x', s: '..x...x...x...x.', b: 'x..x..x...x..x.x', n: [42, 42, 45, 40], ch: [0, 3, 7, 10] },
  food: { bpm: 118, k: 'x.....x.x.......', c: '....x..x....x...', s: 'x.xxx.xxx.xxx.xx', b: 'x...x...x..x.x..', n: [48, 53, 55, 53], ch: [0, 4, 7] },
  nigeria: { bpm: 100, k: 'x..x..x...x.x...', c: '......x.....x...', s: 'x..x..x.x..x..x.', b: 'x.x..x..x.x..x..', n: [43, 48, 43, 50], ch: [0, 4, 7] },
  science: { bpm: 86, k: 'x......x..x.....', c: '....x.......x...', s: 'x.x.x.x.x.x.x.x.', b: 'x.......x..x....', n: [41, 48, 45, 43], ch: [0, 4, 7, 11] },
  skills: { bpm: 122, k: 'x...x...x...x...', c: '....x.......x...', s: '..x...x...x.x.x.', b: '..x...x...x...x.', n: [45, 48, 50, 43], ch: [0, 3, 7] },
  nature: { bpm: 104, k: 'x.x..x..x.x..x..', c: '...x..x....x..x.', s: 'xx.xxx.xxx.xxx.x', b: 'x..x..x.x..x..x.', n: [40, 43, 45, 43], ch: [0, 7, 12] },
  money: { bpm: 72, k: 'x.....x..x......', c: '........x.......', s: 'xxxxxxxxxxxxxxxx', b: 'x.....x..x..x...', n: [41, 41, 44, 39], ch: [0, 3, 7] },
  maths: { bpm: 96, k: 'x...x.x.x...x.x.', c: '....x.......x...', s: 'x.x.x.x.x.x.x.x.', b: 'x..x..x.x..x..x.', n: [48, 45, 41, 43], ch: [0, 4, 7] },
  words: { bpm: 82, k: 'x.....x...x.....', c: '....x.......x...', s: 'x..x..x.x..x..x.', b: 'x.....x.x.......', n: [41, 45, 46, 48], ch: [0, 4, 7, 9] },
  tech: { bpm: 126, k: 'x...x...x...x...', c: '....x.......x.x.', s: '..x.x.x...x.x.x.', b: 'x.xx..x.x.xx..x.', n: [40, 40, 43, 38], ch: [0, 3, 7] },
  world: { bpm: 108, k: 'x..x...x..x.x...', c: '....x.......x...', s: 'x.xxx.x.x.xxx.x.', b: 'x..x..x.x..x....', n: [45, 41, 48, 43], ch: [0, 4, 7] },
};
/** A beat's name is its groove's, an i18n key: `fd_beat_<groove>`. */

const STORE = 'ax:feed-sound';
const hz = (m: number) => 440 * 2 ** ((m - 69) / 12);
let ac: AudioContext | null = null;
let out: GainNode;
let noise: AudioBuffer;
let layers: GainNode[] = [];
/** When the tune's notes fall, and how it climbs the chord. */
const TUNES: [steps: number[], climb: number][] = [[[0, 3, 6, 8, 10, 14], 7], [[0, 4, 6, 10, 12, 13], 5], [[2, 3, 7, 8, 11, 14, 15], 3]];
let song: (Beat & { shift: number; tune: number; speed: number }) | null = null;
let songKey: string | null = null;
let step = 0;
let next = 0;
let fast = 1;
let level = 0;
let timer: ReturnType<typeof setInterval> | null = null;
let on = true;
if (typeof window !== 'undefined') { try { on = localStorage.getItem(STORE) !== 'off'; } catch { /* storage off */ } }
const listeners = new Set<() => void>();

const gain = (v: number, to: AudioNode) => { const g = ac!.createGain(); g.gain.value = v; g.connect(to); return g; };
function tone(f: number, t: number, len: number, vol: number, to: AudioNode, type: OscillatorType = 'sine', slide?: number) {
  const o = ac!.createOscillator(), g = gain(0, to);
  o.type = type;
  o.frequency.setValueAtTime(f, t);
  if (slide) o.frequency.exponentialRampToValueAtTime(slide, t + len * 0.6);
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(vol, t + 0.006);
  g.gain.exponentialRampToValueAtTime(0.0001, t + len);
  o.connect(g); o.start(t); o.stop(t + len + 0.02);
}
function hiss(t: number, len: number, vol: number, f: number, to: AudioNode, type: BiquadFilterType = 'bandpass') {
  const s = ac!.createBufferSource(), b = ac!.createBiquadFilter(), g = gain(vol, to);
  s.buffer = noise; b.type = type; b.frequency.value = f; b.connect(g);
  g.gain.setValueAtTime(vol, t);
  g.gain.exponentialRampToValueAtTime(0.0001, t + len);
  s.connect(b); s.start(t, Math.random() * 0.5); s.stop(t + len);
}
function run() {
  if (!song || !ac || ac.state !== 'running') return;
  if (next < ac.currentTime) next = ac.currentTime + 0.05;
  const len = 60 / (song.bpm * song.speed * fast) / 4, [falls, climb] = TUNES[song.tune];
  while (next < ac.currentTime + 0.16) {
    const i = step % 16, bar = Math.floor(step / 16) % 4, root = song.n[bar] + song.shift;
    if (song.k[i] === 'x') tone(130, next, 0.22, 0.95, layers[0], 'sine', 42);
    if (song.c[i] === 'x') hiss(next, 0.13, 0.5, 1700, layers[0]);
    if (song.s[i] === 'x') hiss(next, 0.045, i % 4 ? 0.1 : 0.17, 8000, layers[0], 'highpass');
    if (song.b[i] === 'x') tone(hz(root), next, 0.26, 0.75, layers[1], 'triangle', hz(root - 0.6));
    if (i === 0 || i === 6 || i === 11) for (const n of song.ch) tone(hz(root + 24 + n), next, 0.3, 0.13, layers[2], 'triangle');
    if (falls.includes(i)) tone(hz(root + 36 + song.ch[(step * climb + bar) % song.ch.length]), next, 0.16, 0.12, layers[3], 'square');
    next += len; step++;
  }
}
/** The timer runs only while there is something to play: a silent page costs nothing. */
function clock() {
  const want = Boolean(ac && song && on);
  if (want && !timer) timer = setInterval(run, 50);
  if (!want && timer) { clearInterval(timer); timer = null; }
}
const fx = (f: (t: number) => void) => { if (ac && on && ac.state === 'running') f(ac.currentTime + 0.01); };

/** An iPhone may refuse sound (a call, another app has it): the quiz goes on quietly, and the next tap asks again. */
const wake = (a: AudioContext) => { void a.resume().catch(() => {}); };

export const feedSound = {
  init() {
    if (ac) { if (ac.state !== 'running' && !document.hidden) wake(ac); return; }
    const A = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!A) return;
    ac = new A();
    const press = ac.createDynamicsCompressor();
    press.connect(ac.destination);
    out = gain(on ? 0.75 : 0, press);
    layers = [0.55, 0, 0, 0].map((v) => gain(v, out));
    noise = ac.createBuffer(1, ac.sampleRate, ac.sampleRate);
    const d = noise.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    feedSound.combo(level);
    clock();
  },
  isOn: () => on,
  subscribe(f: () => void) { listeners.add(f); return () => { listeners.delete(f); }; },
  toggle() {
    on = !on;
    try { localStorage.setItem(STORE, on ? 'on' : 'off'); } catch { /* storage off */ }
    if (ac) out.gain.setTargetAtTime(on ? 0.75 : 0, ac.currentTime, 0.04);
    clock();
    listeners.forEach((f) => f());
  },
  play(key: string) {
    fast = 1;
    if (key === songKey) return;
    const { song: name, ...way } = readBeat(key);
    songKey = key; song = { ...SONGS[name], ...way }; step = 0;
    if (ac) next = ac.currentTime + 0.12;
    clock();
  },
  stop() { song = null; songKey = null; clock(); },
  /** The last seconds of a clock run a little quicker. */
  hurry(yes: boolean) { fast = yes ? 1.22 : 1; },
  combo(n: number) { level = n; if (ac) layers.forEach((g, i) => { if (i) g.gain.setTargetAtTime(n >= i ? 0.55 : 0, ac!.currentTime, 0.08); }); },
  right(n: number) { fx((t) => [0, 4, 7, 12].forEach((s, i) => tone(hz(72 + Math.min(n, 5) + s), t + i * 0.065, 0.28, 0.3, out, 'triangle'))); },
  wrong() { fx((t) => { tone(190, t, 0.3, 0.45, out, 'sawtooth', 70); hiss(t, 0.12, 0.25, 400, out); }); },
  swipe() { fx((t) => hiss(t, 0.16, 0.14, 2600, out)); },
  tick() { fx((t) => tone(1200, t, 0.05, 0.22, out, 'square')); },
  like() { fx((t) => tone(500, t, 0.1, 0.3, out, 'sine', 1100)); },
  sleep(yes: boolean) { if (ac) { if (yes) void ac.suspend().catch(() => {}); else wake(ac); } },
};
