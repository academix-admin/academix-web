/**
 * An on/off a person taps (like, save, follow): the screen changes in the tap, the server hears about it after.
 *
 *   - Quick taps on the same thing never race: one request is out at a time, and only the last choice is sent after it.
 *   - `send` answers what it now is on the server, or null when it could not be asked. The server's word wins.
 *   - It could not be saved: `paint` puts it back, and the promise answers false, so the caller can say so once.
 *
 * The app's `academix_utils/manager/settle.dart` is the same rule.
 */
type Job = { known: boolean; want: boolean; done: Promise<boolean> };
const jobs = new Map<string, Job>();

export function settle(key: string, was: boolean, want: boolean, paint: (on: boolean) => void, send: (on: boolean) => Promise<boolean | null>): Promise<boolean> {
  paint(want);
  const running = jobs.get(key);
  if (running) { running.want = want; return running.done; }
  const job: Job = { known: was, want, done: Promise.resolve(true) };
  jobs.set(key, job);
  job.done = (async () => {
    // A toggle on the server can answer the other way round when this device was out of date; asking again puts it right.
    for (let n = 0; job.known !== job.want && n < 4; n++) {
      const now = await send(job.want).catch(() => null);
      if (now === null) { jobs.delete(key); paint(job.known); return false; }
      job.known = now;
    }
    jobs.delete(key);
    if (job.known !== job.want) paint(job.known);
    return true;
  })();
  return job.done;
}
