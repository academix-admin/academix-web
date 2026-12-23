# _consent_01_guardian — a parent or guardian approves an under-18 account (D15)

Launch gate §6.2b. NDPA treats under-18s as children; their account is held until a parent or guardian
approves it, and the approval can be withdrawn.

## How it works

1. A signed-in account under 18 (or with no readable date of birth) and no approved consent is **held**:
   - the PostgREST pre-request hook (`enforce_request`) answers `AX_GUARDIAN_CONSENT` (403) to anything
     outside `consent_allowed_path` (the consent calls, the user record, the session calls);
   - `gate_check` returns `Consent.required`, so the Lambdas refuse too.
2. The child types the guardian's email: `guardian_consent_request(p_email, p_locale)`.
   - Refuses a bad address and the child's own email; one per minute, five per day.
   - Stores only the sha256 of a 32-byte token; the token goes to the guardian's inbox through the notify
     Lambda (`send_login_alert`, event `guardian_consent`, shared secret). The child never sees it.
3. The guardian opens `/consent/<token>` (web, no account): `guardian_consent_view` shows the child's first
   name and age; `guardian_consent_decide` approves (with the guardian's full name), declines, or later
   withdraws. A pending link expires after 14 days; a newer request replaces an older one.
4. `guardian_consent_status()` tells the apps whether to show the waiting screen.

Records live in `guardian_consent_table` (RLS on, no grants; definer functions only).

## Files

`.sql`, `.precheck.sql` (enforce_request, guest_allowed_path, gate_check match the mirror), `.test.sql`,
`.rollback.sql` (restores the three hooks and drops the new functions; keeps the table and its records).

## Dry run (23 Dec 2026)

`DRYRUN_OK`: a 13-year-old held, adults and visitors not; bad and own email refused; the token never in the
child's reply; cooldown; email queued to the Lambda; the hook answered AX_GUARDIAN_CONSENT outside the
allow list; gate_check Consent.required; view, approve (name required), no second decision, withdraw.

## Before applying

- The Lambda handles `guardian_consent` (deployed 23 Dec).
- Web (GuardianGate, /consent) and app (GuardianGate) are live, so a held account sees the consent screen.
- **SES is in sandbox**: until production access is granted, the email reaches only verified addresses.

## Applied

23 Dec 2026, with the owner's permission, after the web deploy (Vercel: success) and the Lambda. 5 accounts
held at once, the test account among them (its date of birth is under 18).

**Bug found right after, fixed by `_consent_01b_signin`:** `gate_new_session` (a trigger on auth.sessions)
refuses a sign-in on any `gate_check` status, so a held account could not sign in at all (Supabase Auth 500)
and never reached the parent screen. The hold now skips sign-in, sign-up, recovery and the login PIN. Proved
live: the test account signs in, every other call is refused with AX_GUARDIAN_CONSENT, and the parent screen
covers the app.
