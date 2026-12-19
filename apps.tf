# App repos belong to their teams. They are looked up, so Terraform can never delete one.
data "github_repository" "app" {
  for_each = local.apps
  name     = split("/", each.value.repo)[1]
  lifecycle {
    postcondition {
      condition     = self.repo_id == each.value.repositoryId
      error_message = "The repo ${each.value.repo} is not the one in the registry."
    }
  }
}

data "github_user" "approver" {
  for_each = toset(flatten([for a in local.apps : a.approvers]))
  username = each.value
}

resource "github_repository_environment" "protected" {
  for_each            = local.protected
  repository          = data.github_repository.app[each.value.app].name
  environment         = each.value.environment
  prevent_self_review = false # the platform checks this itself, and is tested on it
  can_admins_bypass   = false
  reviewers { users = [for login in each.value.approvers : data.github_user.approver[login].id] }
}

resource "github_repository_ruleset" "app_main" {
  for_each    = local.apps
  repository  = data.github_repository.app[each.key].name
  name        = "main"
  target      = "branch"
  enforcement = "active"
  conditions {
    ref_name {
      include = ["refs/heads/main"]
      exclude = []
    }
  }
  rules {
    pull_request { required_approving_review_count = 0 } # 1 once there is a second member
    required_status_checks {
      required_check {
        context        = "verify / passed"
        integration_id = local.github_actions
      }
    }
  }
}
