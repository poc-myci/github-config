# The list of apps. It is read from stable, which accepts only commits that passed CI.
data "github_repository_file" "registry" {
  repository = "delivery"
  branch     = "stable"
  file       = "apps/apps.yaml"
}

locals {
  registry = yamldecode(data.github_repository_file.registry.content).apps
  apps     = { for a in local.registry : a.app => a if length(a.environments) > 0 }
  # Only prod waits for an approver.
  protected = merge([for name, a in local.apps : {
    for env in a.environments : "${name}:${env}" => { app = name, environment = env, approvers = a.approvers } if env == "prod"
  }]...)
}
