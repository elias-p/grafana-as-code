#!/usr/bin/env bash
# Applies one environment to a throw-away Grafana, tests it, and checks that a second run changes nothing.
# Usage: ./scripts/try_local.sh test|prod   (env: GRAFANA_URL, GRAFANA_AUTH). Never point it at a real Grafana.
set -euo pipefail
cd "$(dirname "$0")/.."
ENV=${1:?test or prod}
case "${GRAFANA_URL:?}" in http://127.0.0.1:*|http://localhost:*) ;; *) echo "Only for a local Grafana"; exit 1;; esac
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp -r terraform alerts dashboards scripts "$work"
find "$work/terraform" -name "*.tfstate*" -type f -delete
cd "$work/terraform"
export TF_DATA_DIR="$work/data"
for _ in $(seq 60); do curl -sf "$GRAFANA_URL/api/health" >/dev/null && break; sleep 2; done
# the real Grafana already has this contact point, so make a stand-in
name=$(sed -n 's/^contact_point *= *"\([^"]*\)".*/\1/p' "envs/$ENV.tfvars")
if [ -n "$name" ]; then
  python3 - "$name" <<'PY'
import base64, json, os, sys, urllib.request
url, auth = os.environ["GRAFANA_URL"], os.environ["GRAFANA_AUTH"]
head = {"Content-Type": "application/json", "Authorization": "Basic " + base64.b64encode(auth.encode()).decode() if ":" in auth else "Bearer " + auth}
api = url + "/api/v1/provisioning/contact-points"
if not any(c["name"] == sys.argv[1] for c in json.load(urllib.request.urlopen(urllib.request.Request(api, headers=head)))):
    body = {"name": sys.argv[1], "type": "email", "settings": {"addresses": "nobody@example.com"}}
    urllib.request.urlopen(urllib.request.Request(api, json.dumps(body).encode(), head))
PY
fi
terraform init -input=false -no-color >/dev/null
terraform workspace new "$ENV" >/dev/null
terraform validate -no-color | grep -E "^Success|Error:"
terraform apply -input=false -no-color -auto-approve -var-file="envs/$ENV.tfvars" | grep -E "^Apply|Error:"
terraform output -json expected | python3 ../scripts/smoke_test.py 3
terraform plan -input=false -no-color -detailed-exitcode -var-file="envs/$ENV.tfvars" >/dev/null || { echo "PROBLEM: a second run wants to change something"; exit 1; }
echo "OK: $ENV works and a second run changes nothing"
