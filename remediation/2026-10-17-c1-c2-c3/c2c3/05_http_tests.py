"""HTTP tests for the C2/C3 migration, through PostgREST and GoTrue exactly as the apps reach them.

Run against the LOCAL test stack first, then against production right after 02 is applied.
Standard library only. Secrets come from an env file you keep OUTSIDE every repository; nothing
secret is printed.

    python 05_http_tests.py --env C:\\secrets\\academix-c2c3-local.env
    python 05_http_tests.py --env C:\\secrets\\academix-c2c3-prod.env --no-writes   (read/deny checks only)

Env file keys:
    SUPABASE_URL        https://<ref>.supabase.co, or http://127.0.0.1:54321 for the local stack
    ANON_KEY            the project's anon key
    SERVICE_ROLE_KEY    the service-role key (only for H9-H11, the server-side consume path)
    TEST_EMAIL          an ordinary test account (NOT staff). Production: a real sign-up you control
    TEST_PASSWORD
    REDIRECT_LINK_ID    a link id the app really uses; default "topup"

Exit code 0 only if every case passes.
"""
import argparse, json, sys, urllib.error, urllib.request, uuid


def load_env(path):
    env = {}
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip().strip('"')
    return env


def call(method, url, key, token=None, body=None):
    headers = {"apikey": key, "Authorization": f"Bearer {token or key}", "Content-Type": "application/json"}
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            raw = r.read().decode() or "null"
            return r.status, json.loads(raw)
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, raw


results = []


def check(label, ok, detail=""):
    results.append(ok)
    print(f"  {'PASS' if ok else 'FAIL'}  {label}" + (f"  ({detail})" if detail else ""))


def refused(status, body):
    """PostgREST refuses with 401 (anon) or 403 (signed in) and SQLSTATE 42501, or 404 when the
    function is not visible to the role. A 2xx is never a refusal."""
    code = body.get("code") if isinstance(body, dict) else None
    return status in (401, 403, 404) and (code in ("42501", "PGRST202", None) or status == 404), f"HTTP {status} {code}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--env", required=True)
    ap.add_argument("--no-writes", action="store_true",
                    help="skip H8-H11 (they create and consume one redirect row)")
    a = ap.parse_args()
    env = load_env(a.env)
    base = env["SUPABASE_URL"].rstrip("/")
    anon = env["ANON_KEY"]
    link = env.get("REDIRECT_LINK_ID", "topup")
    rest = f"{base}/rest/v1"

    # Sign in the ordinary test user (the token is held in memory only).
    status, body = call("POST", f"{base}/auth/v1/token?grant_type=password", anon,
                        body={"email": env["TEST_EMAIL"], "password": env["TEST_PASSWORD"]})
    if status != 200:
        print(f"Could not sign in the test user: HTTP {status}")
        sys.exit(2)
    user_token, user_id = body["access_token"], body["user"]["id"]

    print("C2: the redirect tables")
    for who, tok in (("anon", None), ("signed-in user", user_token)):
        for table in ("redirect_consume_table", "redirect_link_table"):
            ok, d = refused(*call("GET", f"{rest}/{table}?select=*&limit=1", anon, tok))
            check(f"H1 {who} cannot read {table}", ok, d)
    ok, d = refused(*call("POST", f"{rest}/redirect_consume_table", anon, user_token,
                          {"users_id": user_id, "redirect_link_id": link}))
    check("H2 signed-in user cannot insert into redirect_consume_table", ok, d)
    for who, tok in (("anon", None), ("signed-in user", user_token)):
        ok, d = refused(*call("POST", f"{rest}/rpc/consume_redirect", anon, tok, {"p_redirect_id": str(uuid.uuid4())}))
        check(f"H3 {who} cannot call consume_redirect", ok, d)
    ok, d = refused(*call("POST", f"{rest}/rpc/create_redirect_consumer", anon, None, {"p_redirect_to": link}))
    check("H4 anon cannot call create_redirect_consumer", ok, d)
    status, body = call("POST", f"{rest}/rpc/fetch_redirect_links", anon, None, {"p_links": [link]})
    check("H5 anon can still fetch redirect links", status == 200 and isinstance(body, dict), f"HTTP {status}")

    print("C3: update_user_payment")
    payload = {"event": "PaymentEvent.charge", "amount": 1, "currency": "NGN", "status": "SUCCESSFUL",
               "reference": "ADC-C2C3-HTTP-PROBE", "id": "1", "service": "FLUTTERWAVE", "fw_fee": 0}
    for who, tok in (("anon", None), ("signed-in user", user_token)):
        ok, d = refused(*call("POST", f"{rest}/rpc/update_user_payment", anon, tok, payload))
        check(f"H6 {who} cannot call update_user_payment", ok, d)

    if a.no_writes:
        print("Skipped H8-H11 (--no-writes).")
    else:
        print("The real redirect flow still works")
        status, body = call("POST", f"{rest}/rpc/create_redirect_consumer", anon, user_token, {"p_redirect_to": link})
        made = status == 200 and isinstance(body, dict) and body.get("status") == "Redirect.success"
        check("H8 signed-in user creates a redirect consumer (as the app does)", made,
              f"HTTP {status} {body.get('status') if isinstance(body, dict) else ''}")
        if made:
            consume_id = body["redirectTo"].rstrip("/").split("/")[-1]
            service = env["SERVICE_ROLE_KEY"]
            s1, b1 = call("POST", f"{rest}/rpc/consume_redirect", service, None, {"p_redirect_id": consume_id})
            check("H9 the service role consumes it (as /api/consume-redirect does)",
                  s1 == 200 and b1.get("status") == "Redirect.accept", f"HTTP {s1} {b1.get('status')}")
            check("H10 ...for the right user", b1.get("userId") == user_id)
            s2, b2 = call("POST", f"{rest}/rpc/consume_redirect", service, None, {"p_redirect_id": consume_id})
            check("H11 a consume id works only once", s2 == 200 and b2.get("status") == "Redirect.reject",
                  f"{b2.get('status')}")

    failed = results.count(False)
    print(f"\n{len(results) - failed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
