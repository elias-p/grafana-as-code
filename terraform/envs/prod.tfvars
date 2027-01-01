folder_title = "Monitoring"
uid_prefix   = "prod-"
sets         = ["servers", "network"] # "apps" is only for the practice lab

# Start with false. Compare with the old tool, then change to true in its own pull request.
notify        = false
contact_point = "lab-email" # must already exist in the real Grafana
