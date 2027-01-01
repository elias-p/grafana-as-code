#!/usr/bin/env python3
"""Checks alerts/*.yaml and dashboards/*/*.json without touching Grafana.
Usage: python3 scripts/check.py [promtool]   (give promtool's path to check every PromQL query too)"""
import json, pathlib, re, subprocess, sys, tempfile
import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = {"prometheus", "loki", "tempo"}
KEYS = {"severity", "for", "datasource", "summary", "expr"}
errors, promql = [], []

class Loader(yaml.SafeLoader):
    pass

def no_duplicates(loader, node):
    keys = [loader.construct_object(k) for k, _ in node.value]
    for k in {k for k in keys if keys.count(k) > 1}:
        errors.append(f"{node.start_mark.name}: '{k}' is there twice")
    return loader.construct_mapping(node, deep=True)
Loader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, no_duplicates)

names = {}
for path in sorted((ROOT / "alerts").glob("*.yaml")):
    with path.open() as f:
        rules = yaml.load(f, Loader) or {}
    for name, r in rules.items():
        where = f"alerts/{path.name}: {name}"
        if set(r) != KEYS:
            errors.append(f"{where}: needs exactly {sorted(KEYS)}, has {sorted(r)}")
            continue
        if name in names:
            errors.append(f"{where}: this name is also in {names[name]}")
        names[name] = path.name
        if r["severity"] not in ("critical", "warning"):
            errors.append(f"{where}: severity must be critical or warning")
        if not re.fullmatch(r"\d+[smh]", str(r["for"])):
            errors.append(f"{where}: 'for' must look like 5m")
        if r["datasource"] not in SOURCES - {"tempo"}:
            errors.append(f"{where}: datasource must be prometheus or loki")
        if r["datasource"] == "prometheus":
            promql.append((where, r["expr"]))

uids = {}
for path in sorted((ROOT / "dashboards").glob("*/*.json")):
    where = f"dashboards/{path.parent.name}/{path.name}"
    text = path.read_text()
    for var in set(re.findall(r"\$\{(\w+)", text)) - SOURCES:
        errors.append(f"{where}: unknown ${{{var}}}. Write a Grafana variable as $${{{var}}}")
    try:
        d = json.loads(text)
    except ValueError as e:
        errors.append(f"{where}: not valid JSON ({e})")
        continue
    if not d.get("uid") or not d.get("title"):
        errors.append(f"{where}: needs a uid and a title")
    if d.get("id") is not None:
        errors.append(f"{where}: remove the top 'id' (it belongs to one Grafana only)")
    # Terraform puts test- or prod- in front and cuts at 40 characters
    short = str(d.get("uid"))[:33]
    if short in uids:
        errors.append(f"{where}: uid is too close to the one in {uids[short]}")
    uids[short] = where
    for p in d.get("panels", []):
        for t in p.get("targets", []):
            if (t.get("datasource") or p.get("datasource") or {}).get("uid") not in {f"${{{s}}}" for s in SOURCES}:
                errors.append(f"{where}: panel '{p.get('title')}' must use ${{prometheus}}, ${{loki}} or ${{tempo}} as its data source")
            elif (t.get("datasource") or p["datasource"])["uid"] == "${prometheus}" and "$" not in t["expr"]:
                promql.append((f"{where}: {p.get('title')}", t["expr"]))

# dashboards/*.yaml: the short ones that terraform/dashboards.tf turns into full dashboards
PANEL = {"title", "type", "source", "unit", "legend", "limits", "expr"}
for path in sorted((ROOT / "dashboards").glob("*.yaml")):
    with path.open() as f:
        d = yaml.load(f, Loader)
    where = f"dashboards/{path.name}"
    if path.stem in uids:
        errors.append(f"{where}: this name is also the uid of {uids[path.stem]}")
    uids[path.stem] = where
    known = {v["name"] for v in d.get("variables", [])}
    for section in d["sections"]:
        for p in section["panels"]:
            spot = f"{where}: {p.get('title')}"
            source = p.get("source", "prometheus")
            if not {"title", "expr"} <= set(p) <= PANEL:
                errors.append(f"{spot}: needs title and expr, and may have {sorted(PANEL - {'title', 'expr'})}")
                continue
            if source not in SOURCES | {"azure"}:
                errors.append(f"{spot}: source must be prometheus, loki, tempo or azure")
            if p.get("type", "lines") not in ("lines", "bars", "stat", "table", "logs"):
                errors.append(f"{spot}: type must be lines, bars, stat, table or logs")
            for var in set(re.findall(r"\$(\w+)", p["expr"])) - known - {"__rate_interval", "__auto", "__timeFilter"}:
                errors.append(f"{spot}: ${var} is not in this dashboard's variables")
            if source == "prometheus":
                promql.append((spot, re.sub(r"\$\w+", "x", p["expr"].replace("$__rate_interval", "5m"))))

if len(sys.argv) > 1:
    for where, expr in promql:
        with tempfile.NamedTemporaryFile("w", suffix=".yaml") as f:
            json.dump({"groups": [{"name": "x", "rules": [{"record": "x", "expr": expr}]}]}, f)
            f.flush()
            out = subprocess.run([sys.argv[1], "check", "rules", "--lint=none", f.name], capture_output=True, text=True)
        if out.returncode:
            errors.append(f"{where}: bad PromQL: {(out.stderr or out.stdout).strip().splitlines()[-1]}")

for e in errors:
    print("PROBLEM:", e)
print(f"{len(names)} alerts, {len(uids)} dashboards, {len(promql)} PromQL queries, {len(errors)} problems")
sys.exit(bool(errors))
