# Monitoring as code for Grafana

Terraform makes dashboards and alerts in a Grafana you already have. It makes nothing in Azure or any other cloud.

| It makes | Where |
|---|---|
| Dashboards for servers, apps (APM) and logs, where new servers and apps show up by themselves | `dashboards/*.yaml` |
| The dashboards moved over from the lab | `dashboards/servers`, `network`, `apps` |
| Alerts for servers, network and apps | `alerts/` |
| A mute timing, so new alerts stay silent until you are ready | `terraform/envs/` |

It never changes folders, contact points or notification policies that it did not make.

## You need

- Terraform 1.9 or newer
- The address of your Grafana, and a service account token (glsa_) with the **Editor** role: Administration, Service accounts
- Metrics and logs that already arrive in Grafana

## 1. Give Terraform access

Linux, macOS or Cloud Shell:

```bash
export GRAFANA_URL=https://NAME.grafana.net
read -rsp "Paste the glsa_ token: " GRAFANA_AUTH; export GRAFANA_AUTH
```

Windows PowerShell:

```powershell
$env:GRAFANA_URL = "https://NAME.grafana.net"
$env:GRAFANA_AUTH = [System.Net.NetworkCredential]::new("", (Read-Host "Paste the glsa_ token" -AsSecureString)).Password
```

## 2. Try the test settings

They go in their own folder, **Monitoring test**, and never send a message. In `envs/test.tfvars`, set `contact_point` to the name of one that already exists in your Grafana (Alerting, Notification configuration).

```bash
cd terraform
terraform init
terraform workspace new test
terraform plan -var-file=envs/test.tfvars -out=tf.plan
terraform apply tf.plan
terraform output -json expected | python3 ../scripts/smoke_test.py
```

The last command asks Grafana if every alert really runs.

Remove the test again: `terraform destroy -var-file=envs/test.tfvars`

## 3. Use the real settings

Look at `envs/prod.tfvars` first:

- `contact_point` must be the name of one that already exists in that Grafana. If you leave it empty and set `alert_email`, Terraform makes one, but Grafana Cloud refuses an address that is not a user of that Grafana.
- `notify = false` keeps the alerts silent while you compare them with the old tool. Change it to `true` and apply again when you trust them.
- If the data sources are not the Grafana Cloud defaults, add their uids:

```hcl
datasources = { prometheus = "UID", loki = "UID", tempo = "UID" }
```

```bash
terraform workspace new prod
terraform plan -var-file=envs/prod.tfvars -out=tf.plan
terraform apply tf.plan
```

Next time, use `terraform workspace select prod` in place of `new`.

## What each dashboard needs

| Dashboard | Needs |
|---|---|
| Servers | node_exporter metrics, for example from Alloy. The error logs panel needs `job="journal"` and `host` labels in Loki |
| Applications (APM) | Apps that send OpenTelemetry metrics, traces and logs |
| Logs | Any logs in Loki. The Host list needs a `host` label |
| Azure logs (optional) | An Azure Monitor data source in Grafana and a Log Analytics workspace, both already there |

Terraform makes the Azure logs dashboard only when you add this to your settings file:

```hcl
azure_logs = {
  datasource = "UID of the Azure Monitor data source"
  workspace  = "/subscriptions/ID/resourceGroups/GROUP/providers/Microsoft.OperationalInsights/workspaces/NAME"
}
```

## Keep the state

Terraform remembers what it made in `terraform/terraform.tfstate.d`. Keep that folder. Without it, Terraform makes everything a second time. Azure Cloud Shell can lose it when it closes, so run this on a computer or server that stays.

## Change something

- **Alert:** edit a file in `alerts/`. Each block has severity, for, datasource, summary and expr.
- **Dashboard, the short way:** edit `dashboards/servers.yaml`, `apm.yaml` or `logs.yaml`. One line is one panel, and Terraform works out the size and place. `type` is lines, bars, stat, table or logs. `source` is prometheus, loki, tempo or azure. For a new dashboard, add `dashboards/NAME.yaml` and put NAME in the `dashboards` setting. An example of a panel:

```yaml
- { title: Memory used, unit: percent, legend: "{{instance}}", expr: '(1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes) * 100' }
```

- **Dashboard, from Grafana:** choose Export as JSON and save it in `dashboards/servers`, `network` or `apps`. Use `${prometheus}`, `${loki}` or `${tempo}` as the data source uid. Write Grafana's own variables with two dollar signs, such as `$${host}`. Remove the top `id`.
- **What goes where:** `sets` in `terraform/envs/*.tfvars`. The `apps` set belongs to the practice lab.

Check it with `python3 scripts/check.py`, then plan and apply.

If you keep this in GitHub, `.github/workflows/check.yml` checks every pull request on a throw-away Grafana. It needs no accounts or passwords, and it never applies to your real Grafana.
