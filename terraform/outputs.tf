# scripts/smoke_test.py compares these with what Grafana really has
output "expected" {
  value = {
    folder_uid     = grafana_folder.main.uid
    dashboard_uids = sort(concat([for d in grafana_dashboard.all : d.uid], [for d in grafana_dashboard.simple : d.uid]))
    alerts         = sort(flatten([for s, rules in local.alerts : [for name, _ in rules : "${s}/${name}"]]))
  }
}
