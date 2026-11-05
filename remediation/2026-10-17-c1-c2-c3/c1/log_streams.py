"""Delete a log group's streams that end before a moment (the deploy that stopped the secret logging).

Dry run unless --apply. Streams with any event at or after --before are kept, so logs written by the
fixed code survive. Prints counts and stream names only, never log content.

  python log_streams.py plan  /aws/lambda/leave_active_quiz_pool --before 2026-10-20T10:00:00Z
  python log_streams.py purge /aws/lambda/leave_active_quiz_pool --before 2026-10-20T10:00:00Z --apply

Region eu-north-1, AWS CLI v2 on PATH, standard library only.
"""
import argparse, datetime, json, subprocess, sys

REGION = "eu-north-1"

def aws(*args):
    r = subprocess.run(["aws", *args, "--region", REGION, "--output", "json"], capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if r.returncode:
        sys.exit(r.stderr.strip()[:400])
    return json.loads(r.stdout) if r.stdout.strip() else {}

def old_streams(group, before_ms):
    out, token = [], None
    while True:
        page = aws("logs", "describe-log-streams", "--log-group-name", group, *(["--next-token", token] if token else []))
        for s in page.get("logStreams", []):
            last = s.get("lastEventTimestamp") or s.get("creationTime", 0)
            if last < before_ms:
                out.append(s)
        token = page.get("nextToken")
        if not token or not page.get("logStreams"):
            return out

def main():
    p = argparse.ArgumentParser()
    p.add_argument("mode", choices=["plan", "purge"])
    p.add_argument("group")
    p.add_argument("--before", required=True, help="ISO 8601 UTC, e.g. 2026-10-20T10:00:00Z")
    p.add_argument("--apply", action="store_true", help="purge only: actually delete")
    a = p.parse_args()
    before = datetime.datetime.fromisoformat(a.before.replace("Z", "+00:00"))
    before_ms = int(before.timestamp() * 1000)
    streams = old_streams(a.group, before_ms)
    size = sum(s.get("storedBytes", 0) for s in streams)
    print(f"{a.group}: {len(streams)} streams end before {before.isoformat()} ({size / 1e6:.1f} MB)")
    if a.mode == "plan" or not a.apply:
        print("dry run: nothing deleted" + ("" if a.mode == "plan" else " (add --apply)"))
        return
    for s in streams:
        aws("logs", "delete-log-stream", "--log-group-name", a.group, "--log-stream-name", s["logStreamName"])
    left = old_streams(a.group, before_ms)
    print(f"deleted {len(streams) - len(left)}; streams still ending before the cut: {len(left)}")

if __name__ == "__main__":
    main()
