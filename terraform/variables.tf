variable "folder_title" {
  description = "Main Grafana folder for this environment. It must not exist yet."
  type        = string
}

variable "uid_prefix" {
  description = "Short text put before every dashboard uid, so test and prod can share one Grafana"
  type        = string
  validation {
    condition     = can(regex("^[a-z]{2,6}-$", var.uid_prefix))
    error_message = "Use 2 to 6 small letters and a dash, such as test- or prod-."
  }
}

variable "sets" {
  description = "Which alert files and dashboard folders to install"
  type        = set(string)
}

variable "contact_point" {
  description = "Name of a contact point that already exists in Grafana. Leave empty to make one from alert_email."
  type        = string
  default     = ""
}

variable "alert_email" {
  description = "Address for alerts, used only when contact_point is empty. Grafana Cloud can refuse an address that is not a user of that Grafana."
  type        = string
  default     = ""
}

variable "notify" {
  description = "false = alerts are checked and shown, but nobody gets a message"
  type        = bool
}

variable "datasources" {
  description = "Data source uids in this Grafana. The defaults are the ones in Grafana Cloud."
  type        = map(string)
  default = {
    prometheus = "grafanacloud-prom"
    loki       = "grafanacloud-logs"
    tempo      = "grafanacloud-traces"
  }
}

variable "dashboards" {
  description = "Which files dashboards/NAME.yaml to turn into a dashboard"
  type        = set(string)
  default     = ["servers", "apm", "logs"]
}

variable "azure_logs" {
  description = "Optional Azure logs dashboard: the uid of an Azure Monitor data source that already exists in Grafana, and the resource ID of an existing Log Analytics workspace"
  type        = object({ datasource = string, workspace = string })
  default     = null
}
