# _devices_01: where I am signed in, a page at a time

`my_devices(p_after, p_limit)` answers this device, how many places in all, how many unused for 30 days, and one page of the others (20, never more than 50; `p_after` is `{at, id}` of the last row).
`end_unused_devices()` signs out the caller's other places not used for 30 days, and logs it. Both are new; nothing that is live changes, and applying it signs nobody out.

1. `_devices_01_pages.precheck.sql`: both true. 2. `_devices_01_pages.sql`, as one run. 3. Refresh the mirror, then push the website and app that use it.

Back: push the older website, then `_devices_01_pages.rollback.sql`. Tested on a copy: `node dryrun/run.mjs _devices_01_pages`.
