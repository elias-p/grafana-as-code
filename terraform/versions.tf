terraform {
  required_version = ">= 1.9"
  required_providers {
    grafana = { source = "grafana/grafana", version = "~> 4.57" }
  }
}

# Address and token come from the GRAFANA_URL and GRAFANA_AUTH environment variables
provider "grafana" {}
