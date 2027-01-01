#!/usr/bin/env python3
"""After an apply: asks Grafana if every dashboard and alert is there and if the alert queries run.
Usage: terraform output -json expected | python3 scripts/smoke_test.py [minutes]    (env: GRAFANA_URL, GRAFANA_AUTH)"""
import base64, json, os, sys, time, urllib.error, urllib.request

URL, AUTH = os.environ["GRAFANA_URL"].rstrip("/"), os.environ["GRAFANA_AUTH"]
HEAD = "Basic " + base64.b64encode(AUTH.encode()).decode() if ":" in AUTH else "Bearer " + AUTH
want = json.load(sys.stdin)
end = time.time() + float(sys.argv[1] if len(sys.argv) > 1 else 4) * 60

def get(path):
    req = urllib.request.Request(URL + path, headers={"Authorization": HEAD})
    return json.load(urllib.request.urlopen(req, timeout=30))

missing = []
for uid in want["dashboard_uids"]:
    try:
        get(f"/api/dashboards/uid/{uid}")
    except urllib.error.HTTPError as e:
        missing.append(f"dashboard {uid} (HTTP {e.code})")

while True:
    groups = get("/api/prometheus/grafana/api/v1/rules")["data"]["groups"]
    rules = {f"{g['name']}/{r['name']}": r for g in groups if g.get("folderUid") == want["folder_uid"] for r in g["rules"]}
    waiting = [n for n in want["alerts"] if n not in rules or rules[n]["health"] in ("unknown", "error")
               or rules[n].get("lastEvaluation", "0001").startswith("0001")]
    # an error can pass by itself, for example while a data source is still starting
    if not waiting or time.time() > end:
        break
    time.sleep(10)

missing += [f"alert {n} (not evaluated yet)" for n in waiting if n not in rules or rules[n]["health"] != "error"]
bad = [f"alert {n}: {rules[n].get('lastError') or 'query error'}" for n in want["alerts"] if n in rules and rules[n]["health"] == "error"]
firing = [n for n in want["alerts"] if n in rules and rules[n]["state"] == "firing"]
for x in missing + bad:
    print("PROBLEM:", x)
print(f"{len(want['dashboard_uids'])} dashboards and {len(want['alerts'])} alerts expected, {len(missing) + len(bad)} problems. Firing now: {', '.join(firing) or 'none'}")
sys.exit(bool(missing + bad))
