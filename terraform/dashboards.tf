# Builds the dashboards described in dashboards/*.yaml: server metrics, APM, logs and Azure logs.
# To change one, edit its YAML file. To add one, add a YAML file and put its name in the dashboards setting.
locals {
  simple = {
    for name in setunion(var.dashboards, var.azure_logs == null ? [] : ["azure-logs"]) :
    name => yamldecode(file("${local.root}/dashboards/${name}.yaml"))
  }

  source = {
    prometheus = { type = "prometheus", uid = var.datasources["prometheus"] }
    loki       = { type = "loki", uid = var.datasources["loki"] }
    tempo      = { type = "tempo", uid = var.datasources["tempo"] }
    azure      = { type = "grafana-azure-monitor-datasource", uid = try(var.azure_logs.datasource, "") }
  }

  # Row number where each section starts: one for its title plus its height, for every section before it
  start = {
    for name, d in local.simple : name => [
      for i, s in d.sections : sum(concat([0], [for before in slice(d.sections, 0, i) : before.height + 1]))
    ]
  }
}

resource "grafana_dashboard" "simple" {
  for_each = local.simple
  folder   = grafana_folder.main.uid
  config_json = jsonencode({
    uid           = "${var.uid_prefix}${each.key}"
    title         = each.value.title
    tags          = ["terraform"]
    schemaVersion = 39
    refresh       = "1m"
    time          = { from = "now-3h", to = "now" }

    templating = { list = [for v in try(each.value.variables, []) : merge(
      { name = v.name, label = v.label },
      jsondecode(can(v.query) ? jsonencode({
        type       = "query", query = v.query, refresh = 2, sort = 1
        datasource = local.source[v.source]
        multi      = can(v.all), includeAll = can(v.all), allValue = try(v.all, null)
        current    = can(v.all) ? { text = ["All"], value = ["$__all"] } : null
      }) : jsonencode({ type = "textbox", query = "" }))
    )] }

    panels = flatten([for i, s in each.value.sections : concat(
      [{
        id      = (i + 1) * 100, type = "row", title = s.title, collapsed = false, panels = []
        gridPos = { x = 0, y = local.start[each.key][i], w = 24, h = 1 }
      }],
      [for j, p in s.panels : {
        id          = (i + 1) * 100 + j + 1
        title       = p.title
        type        = try(p.type, "lines") == "lines" || try(p.type, "") == "bars" ? "timeseries" : p.type
        gridPos     = { x = j * floor(24 / length(s.panels)), y = local.start[each.key][i] + 1, w = floor(24 / length(s.panels)), h = s.height }
        datasource  = local.source[try(p.source, "prometheus")]
        targets     = [jsondecode(local.targets["${each.key}/${i}/${j}"])]
        fieldConfig = { overrides = [], defaults = jsondecode(local.fields["${each.key}/${i}/${j}"]) }
        options     = jsondecode(try(p.type, "") == "logs" ? jsonencode({ showTime = true, wrapLogMessage = true, sortOrder = "Descending", enableLogDetails = true }) : "{}")
      }]
    )])
  })
}

# The parts of a panel that depend on its type and source
locals {
  flat = merge(flatten([for name, d in local.simple : [for i, s in d.sections : [for j, p in s.panels : { "${name}/${i}/${j}" = p }]]])...)

  targets = { for key, p in local.flat : key => try(p.source, "prometheus") == "azure" ? jsonencode({
    refId = "A", queryType = "Azure Log Analytics", datasource = local.source["azure"]
    azureLogAnalytics = {
      query        = p.expr, resources = [var.azure_logs.workspace], dashboardTime = true, timeColumn = "TimeGenerated"
      resultFormat = try(p.type, "") == "bars" ? "time_series" : "table"
    }
    }) : try(p.source, "prometheus") == "tempo" ? jsonencode({
    refId = "A", queryType = "traceql", query = p.expr, limit = 20, tableType = "traces", datasource = local.source["tempo"]
    }) : jsonencode({
    refId        = "A", expr = p.expr, datasource = local.source[try(p.source, "prometheus")]
    queryType    = try(p.type, "") == "stat" ? "instant" : "range"
    instant      = try(p.type, "") == "stat", range = try(p.type, "") != "stat"
    legendFormat = try(p.legend, "")
  }) }

  fields = { for key, p in local.flat : key => jsonencode(merge(
    { unit = try(p.unit, "short") },
    jsondecode(try(p.type, "") == "bars" ? jsonencode({ custom = { drawStyle = "bars", fillOpacity = 60, stacking = { mode = "normal", group = "A" } } }) : "{}"),
    jsondecode(can(p.limits) ? jsonencode({ thresholds = { mode = "absolute", steps = [
      { color = "green", value = null }, { color = "orange", value = p.limits[0] }, { color = "red", value = p.limits[1] }
    ] } }) : jsonencode({ thresholds = { mode = "absolute", steps = [{ color = "green", value = null }] } }))
  )) }
}
