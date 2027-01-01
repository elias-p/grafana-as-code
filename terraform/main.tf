locals {
  root       = "${path.module}/.."
  alerts     = { for s in var.sets : s => yamldecode(file("${local.root}/alerts/${s}.yaml")) }
  dashboards = toset(flatten([for s in var.sets : [for f in fileset("${local.root}/dashboards", "${s}/*.json") : f]]))

  make_contact  = var.contact_point == ""
  contact_point = local.make_contact ? grafana_contact_point.email[0].name : var.contact_point
}

resource "grafana_folder" "main" {
  title = var.folder_title
  lifecycle {
    precondition {
      condition     = var.uid_prefix == "${terraform.workspace}-"
      error_message = "The settings file does not belong to workspace '${terraform.workspace}'. Run: terraform workspace select test (or prod)."
    }
  }
}

resource "grafana_dashboard" "all" {
  for_each = local.dashboards
  folder   = grafana_folder.main.uid
  config_json = jsonencode(merge(
    jsondecode(templatefile("${local.root}/dashboards/${each.value}", var.datasources)),
    { uid = substr("${var.uid_prefix}${jsondecode(templatefile("${local.root}/dashboards/${each.value}", var.datasources)).uid}", 0, 40) }
  ))
}

resource "grafana_contact_point" "email" {
  count = local.make_contact ? 1 : 0
  name  = "${var.uid_prefix}email"
  email { addresses = [var.alert_email] }
  lifecycle {
    precondition {
      condition     = strcontains(var.alert_email, "@")
      error_message = "Set contact_point (one that exists in Grafana) or alert_email."
    }
  }
}

# Silences this environment only: every hour of every day
resource "grafana_mute_timing" "always" {
  count = var.notify ? 0 : 1
  name  = "${var.uid_prefix}no-messages"
  intervals {
    times {
      start = "00:00"
      end   = "24:00"
    }
  }
}

# Each rule names its own contact point, so the notification policies already in Grafana are never touched
resource "grafana_rule_group" "all" {
  for_each         = local.alerts
  name             = each.key
  folder_uid       = grafana_folder.main.uid
  interval_seconds = 60

  dynamic "rule" {
    for_each = each.value
    content {
      name           = rule.key
      for            = rule.value.for
      condition      = "B"
      no_data_state  = "OK"
      exec_err_state = "Error"
      labels         = { severity = rule.value.severity, managed_by = "terraform" }
      annotations    = { summary = rule.value.summary }

      notification_settings {
        contact_point = local.contact_point
        group_by      = ["grafana_folder", "alertname", "instance"]
        mute_timings  = [for m in grafana_mute_timing.always : m.name]
      }
      data {
        ref_id         = "A"
        datasource_uid = var.datasources[rule.value.datasource]
        query_type     = "instant"
        relative_time_range {
          from = 600
          to   = 0
        }
        model = jsonencode({ refId = "A", expr = rule.value.expr, instant = true, queryType = "instant" })
      }
      data {
        ref_id         = "B"
        datasource_uid = "__expr__"
        relative_time_range {
          from = 0
          to   = 0
        }
        # any returned series means the condition in the query is true
        model = jsonencode({ refId = "B", type = "math", expression = "is_number($A)" })
      }
    }
  }
}
