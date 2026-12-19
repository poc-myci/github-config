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

# Workflow files are created once. Later changes go through pull requests in the app repo.
resource "github_repository_file" "verify" {
  for_each       = local.apps
  repository     = data.github_repository.app[each.key].name
  branch         = "main"
  file           = ".github/workflows/verify.yml"
  content        = file("${path.module}/app-workflows/verify.yml")
  commit_message = "Add the platform's workflow verify"
  depends_on     = [github_repository_environment.protected]
  lifecycle { ignore_changes = [content, commit_message, commit_author, commit_email] }
}

# Creating this file starts the first release, so it comes last. Without the environments, GitHub
# would make them itself, with no reviewers.
resource "github_repository_file" "delivery" {
  for_each       = local.apps
  repository     = data.github_repository.app[each.key].name
  branch         = "main"
  file           = ".github/workflows/delivery.yml"
  content        = file("${path.module}/app-workflows/delivery.yml")
  commit_message = "Add the platform's workflow delivery"
  depends_on     = [github_repository_file.verify]
  lifecycle { ignore_changes = [content, commit_message, commit_author, commit_email] }
}

resource "github_repository_ruleset" "app_main" {
  for_each    = local.apps
  depends_on  = [github_repository_file.delivery] # the rule blocks direct pushes, Terraform's included
  repository  = data.github_repository.app[each.key].name
  name        = "main"
  target      = "branch"
  enforcement = "active"
  conditions {
    ref_name {
      include = local.protected_branches
      exclude = []
    }
  }
  rules {
    deletion         = true
    non_fast_forward = true
    pull_request { required_approving_review_count = 0 } # 1 once there is a second member
    required_status_checks {
      do_not_enforce_on_create = true # a new release branch starts at a commit that was checked before
      required_check {
        context        = "verify / passed"
        integration_id = local.github_actions
      }
    }
  }
}
