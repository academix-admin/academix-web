// When a game's next step runs. No AWS here: test.mjs runs this.
//
// Up to 15 minutes away it waits in a queue, which holds each message until its second and costs nothing while it waits. Before, the service
// itself slept for up to a minute, so ten games about to start took every place there was and nobody could join, unlock or pay (XII.6, wall 3).
// Further away, Amazon's scheduler wakes this service early and the queue does the last stretch: the scheduler alone may be a minute late.
export const QUEUE_MAX_S = 900;
export const WAKE_EARLY_MS = 10 * 60_000;

/** What the database sent, or null. */
export function readStep(event) {
  let body;
  try { body = typeof event?.body === 'string' ? JSON.parse(event.body) : event?.body; } catch { return null; }
  const { pools_id, utc_execution_time, task } = body?.record ?? {};
  const at = Date.parse(utc_execution_time ?? '');
  return /^[0-9a-f-]{36}$/i.test(String(pools_id ?? '')) && task && Number.isFinite(at) ? { pools_id, task: String(task), at } : null;
}

/** In the queue with a delay, or a wake-up first. Whole seconds, rounded up: the database does not check the time, so a step must never run early. */
export function plan(at, now = Date.now()) {
  const wait = Math.max(0, Math.ceil((at - now) / 1000));
  return wait <= QUEUE_MAX_S ? { queue: wait } : { wakeAt: new Date(at - WAKE_EARLY_MS).toISOString().slice(0, 19) };
}
