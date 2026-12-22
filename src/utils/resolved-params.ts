/**
 * Parameters for a page embedded inside another (the public About, Rules, Payout, Rates, Rewards...
 * pages shown in a signed-in page or a sheet). Those pages read `searchParams` with React's `use()`.
 * A fresh `Promise.resolve({...})` on every render makes `use()` wait on a new promise each time, and
 * React throws "An unknown Component is an async Client Component" (it broke Reward info on the live
 * site, 22 Dec 2026). This returns the same promise for the same values, already marked fulfilled,
 * so `use()` reads it at once without suspending.
 */
type Fulfilled<T> = Promise<T> & { status?: 'fulfilled'; value?: T };

const cache = new Map<string, Fulfilled<unknown>>();

export function resolvedParams<T extends object>(value: T): Promise<T> {
  const key = JSON.stringify(value);
  let promise = cache.get(key) as Fulfilled<T> | undefined;
  if (!promise) {
    promise = Promise.resolve(value) as Fulfilled<T>;
    promise.status = 'fulfilled';
    promise.value = value;
    cache.set(key, promise as Fulfilled<unknown>);
  }
  return promise;
}
