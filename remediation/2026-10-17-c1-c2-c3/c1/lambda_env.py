"""Change Lambda environment variables WITHOUT ever printing a value.

Why not sync-config.ps1: it pushes a whole local config.json (every secret, possibly stale). This
reads the LIVE configuration, changes only the named variables, and writes it back. New values come
from files you keep outside every repository; a value never appears on a command line or on screen.
Checks print sha256 matches, never values.

Region eu-north-1, AWS CLI v2 on PATH, standard library only.

  python lambda_env.py keys FN                                   names of FN's variables
  python lambda_env.py host FN VAR                               scheme://host of a URL variable
  python lambda_env.py set FN VAR --from-file PATH               set or replace one variable
  python lambda_env.py unset FN VAR --save-to PATH               remove one, saving its value (for rollback)
  python lambda_env.py verify FN VAR --file PATH                 does the live value equal the file?
  python lambda_env.py rotate-flutterwave --secret-file S --public-file P --encryption-file E [--dry-run] [--allow-test]
                                                                 every function holding FLUTTERWAVE_SECRET_KEY
  python lambda_env.py verify-flutterwave --secret-file S --public-file P --encryption-file E
  python lambda_env.py probe-authorizer --token-file PATH        API GW test-invoke of the pools authorizer
"""
import argparse, hashlib, json, os, subprocess, sys, tempfile
from urllib.parse import urlparse

REGION = "eu-north-1"
FW_VARS = {"secret": "FLUTTERWAVE_SECRET_KEY", "public": "FLUTTERWAVE_PUBLIC_KEY",
           "encryption": "FLUTTERWAVE_ENCRYPTION_KEY"}
POOLS_API, POOLS_AUTHORIZER = "335m87qluc", "47aszc"


def aws(*args):
    r = subprocess.run(["aws", *args, "--region", REGION, "--output", "json"], capture_output=True, text=True)
    if r.returncode != 0:
        # The CLI's error text names the operation and parameter, not variable values.
        sys.exit(f"aws {args[0]} {args[1]} failed: {r.stderr.strip()[:400]}")
    return json.loads(r.stdout) if r.stdout.strip() else None


def read_value(path):
    with open(path, encoding="utf-8") as fh:
        value = fh.read().strip()
    if not value:
        sys.exit(f"{path} is empty")
    return value


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()[:12]


def live_env(fn):
    cfg = aws("lambda", "get-function-configuration", "--function-name", fn)
    return (cfg.get("Environment") or {}).get("Variables") or {}


def write_env(fn, variables):
    fd, path = tempfile.mkstemp(suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump({"Variables": variables}, fh)
        aws("lambda", "update-function-configuration", "--function-name", fn,
            "--environment", "file://" + path.replace("\\", "/"))
    finally:
        os.remove(path)
    aws("lambda", "wait", "function-updated-v2", "--function-name", fn)


def cmd_keys(a):
    print("\n".join(sorted(live_env(a.fn))))


def cmd_host(a):
    value = live_env(a.fn).get(a.var)
    if not value:
        sys.exit(f"{a.var} is not set on {a.fn}")
    u = urlparse(value)
    print(f"{u.scheme}://{u.hostname}" + (f":{u.port}" if u.port else ""))


def cmd_set(a):
    env = live_env(a.fn)
    env[a.var] = read_value(a.from_file)
    write_env(a.fn, env)
    ok = digest(live_env(a.fn).get(a.var, "")) == digest(read_value(a.from_file))
    print(f"{a.fn}: {a.var} set ({'verified' if ok else 'MISMATCH'})")
    sys.exit(0 if ok else 1)


def cmd_unset(a):
    env = live_env(a.fn)
    if a.var not in env:
        sys.exit(f"{a.var} is not set on {a.fn}")
    with open(a.save_to, "w", encoding="utf-8") as fh:
        fh.write(env.pop(a.var))
    write_env(a.fn, env)
    print(f"{a.fn}: {a.var} removed; previous value saved to {a.save_to}")


def cmd_verify(a):
    ok = digest(live_env(a.fn).get(a.var, "")) == digest(read_value(a.file))
    print(f"{a.fn}: {a.var} {'matches' if ok else 'DOES NOT match'} the file")
    sys.exit(0 if ok else 1)


def fw_functions():
    out, marker = [], None
    while True:
        page = aws("lambda", "list-functions", *(["--starting-token", marker] if marker else []))
        for f in page.get("Functions", []):
            if FW_VARS["secret"] in ((f.get("Environment") or {}).get("Variables") or {}):
                out.append(f["FunctionName"])
        marker = page.get("NextToken")
        if not marker:
            return sorted(out)


def load_fw(a):
    values = {"secret": read_value(a.secret_file), "public": read_value(a.public_file),
              "encryption": read_value(a.encryption_file)}
    if not getattr(a, "allow_test", False):
        if not values["secret"].startswith("FLWSECK-") or "_TEST" in values["secret"]:
            sys.exit("secret key is not a LIVE secret key (expected FLWSECK-...); use --allow-test for staging")
        if not values["public"].startswith("FLWPUBK-") or "_TEST" in values["public"]:
            sys.exit("public key is not a LIVE public key (expected FLWPUBK-...)")
        if "TEST" in values["encryption"]:
            sys.exit("encryption key looks like a TEST key")
    return values


def cmd_rotate(a):
    values = load_fw(a)
    names = fw_functions()
    print(f"{len(names)} functions hold {FW_VARS['secret']}: {', '.join(names)}")
    for fn in names:
        env = live_env(fn)
        changed = [var for kind, var in FW_VARS.items() if var in env]
        if a.dry_run:
            print(f"  would update {fn}: {', '.join(changed)}")
            continue
        for kind, var in FW_VARS.items():
            if var in env:
                env[var] = values[kind]
        write_env(fn, env)
        print(f"  updated {fn}: {', '.join(changed)}")
    if not a.dry_run:
        cmd_verify_fw(a)


def cmd_verify_fw(a):
    values = load_fw(a)
    bad = 0
    for fn in fw_functions():
        env = live_env(fn)
        for kind, var in FW_VARS.items():
            if var in env and digest(env[var]) != digest(values[kind]):
                print(f"  MISMATCH {fn} {var}")
                bad += 1
    print("all Flutterwave variables match the new keys" if not bad else f"{bad} mismatches")
    sys.exit(1 if bad else 0)


def cmd_probe(a):
    token = read_value(a.token_file) if a.token_file else "not-a-real-token"
    r = aws("apigateway", "test-invoke-authorizer", "--rest-api-id", POOLS_API,
            "--authorizer-id", POOLS_AUTHORIZER, "--headers", f"Authorization=Bearer {token}")
    effect = (r.get("policy") or "")
    effect = "Allow" if '"Allow"' in effect else "Deny" if '"Deny"' in effect else "unknown"
    print(f"authorizer says {effect} for {'the token in the file' if a.token_file else 'a made-up token'}")
    # The test-invoke log is API Gateway's, and it echoes the event it sent (headers included) on its
    # "Endpoint request body" line. What matters is the authorizer's OWN log, in CloudWatch.
    import time
    time.sleep(8)
    group = "/aws/lambda/supabase-authorization-checker"
    streams = aws("logs", "describe-log-streams", "--log-group-name", group, "--order-by", "LastEventTime",
                  "--descending", "--max-items", "1")
    stream = streams["logStreams"][0]["logStreamName"]
    events = aws("logs", "get-log-events", "--log-group-name", group, "--log-stream-name", stream,
                 "--limit", "20")["events"]
    text = "\n".join(e["message"] for e in events)
    leaked = token in text
    print(f"authorizer's own latest log: {'Denied line present' if 'Denied' in text else 'no Denied line'}; "
          f"token {'APPEARS — stop' if leaked else 'does not appear'}")
    sys.exit(1 if leaked else 0)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    x = s.add_parser("keys"); x.add_argument("fn"); x.set_defaults(f=cmd_keys)
    x = s.add_parser("host"); x.add_argument("fn"); x.add_argument("var"); x.set_defaults(f=cmd_host)
    x = s.add_parser("set"); x.add_argument("fn"); x.add_argument("var"); x.add_argument("--from-file", required=True); x.set_defaults(f=cmd_set)
    x = s.add_parser("unset"); x.add_argument("fn"); x.add_argument("var"); x.add_argument("--save-to", required=True); x.set_defaults(f=cmd_unset)
    x = s.add_parser("verify"); x.add_argument("fn"); x.add_argument("var"); x.add_argument("--file", required=True); x.set_defaults(f=cmd_verify)
    for name, fn in (("rotate-flutterwave", cmd_rotate), ("verify-flutterwave", cmd_verify_fw)):
        x = s.add_parser(name)
        x.add_argument("--secret-file", required=True); x.add_argument("--public-file", required=True)
        x.add_argument("--encryption-file", required=True); x.add_argument("--allow-test", action="store_true")
        if name == "rotate-flutterwave":
            x.add_argument("--dry-run", action="store_true")
        x.set_defaults(f=fn)
    x = s.add_parser("probe-authorizer"); x.add_argument("--token-file"); x.set_defaults(f=cmd_probe)
    a = p.parse_args()
    a.f(a)


if __name__ == "__main__":
    main()
