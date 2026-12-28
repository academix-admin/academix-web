# _signin_01: a first visit from a new address can start

Found 28 Dec 2026: somebody in Rwanda pressed Play and read "Could not start. Check your connection". Their connection was fine.

- A session is checked when it is made (`gate_new_session`). The sign-in service passes no country, only the address, so the country comes from `ip_geo_cache`, else from the person's profile.
- A guest and a new Google account have no profile, and a new address is not in the cache. The country was empty, empty is not on any list, so they were refused.
- The refusal also undid the lookup it had just asked for, so the address stayed unknown and was refused every time. An IPv6 address is never looked up at all.
- Accounts got in through their registered country, and our own addresses were known from those sign-ins, so nobody here saw it.

Now an unknown country is let in, and the lookup is kept. A known country that is off, a blocked address, and sign-in switched off for everybody are refused as before. Anything with money asks for the country again by itself, on each request.

Order: `.precheck.sql` (true), `_signin_01_unknown_country.sql`, refresh the mirror. Back: `.rollback.sql`. Tested on a copy: `node dryrun/run.mjs _signin_01_unknown_country`; the same test fails on the old function with "refused: AX_SIGNIN_GATE:Feature.unavailable".

Live since 28 Dec 2026.
