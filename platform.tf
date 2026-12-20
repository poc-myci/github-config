locals {
  github_actions = 15368 # the App ID of GitHub Actions, so that no other app can report a required check

  # In every repo that Terraform manages. A release branch can reach prod, so it has the rules of main.
  protected_branches = ["refs/heads/main", "refs/heads/release/**/*"]

  platform = {
    delivery      = "Proof of concept: a governed delivery platform on GitHub Actions"
    gitops        = "Proof of concept: what should run in each environment"
    clusters      = "Proof of concept: what a cluster admits, and how it runs apps"
    github-config = "Proof of concept: the GitHub setup of the delivery platform, in Terraform"

    app-template      = "Proof of concept: start a new app for the delivery platform from here"
    terraform-modules = "Proof of concept: the infrastructure that an app may ask for, as Terraform modules"
  }
  # Nothing checks these two yet, so their rule for main asks only for a pull request.
  unchecked = toset(["app-template", "terraform-modules"])
}

resource "github_repository" "platform" {
  for_each           = local.platform
  name               = each.key
  description        = each.value
  visibility         = "public" # a free organization has no rulesets for private repos
  has_issues         = true
  has_projects       = true
  has_wiki           = true
  archive_on_destroy = true
  is_template        = each.key == "app-template"
  auto_init          = contains(local.unchecked, each.key) ? true : null # the rule for main needs a first commit
  lifecycle { prevent_destroy = true }
}

# Whoever controls this repo can remove every safeguard.
resource "github_repository_ruleset" "github_config_main" {
  repository  = github_repository.platform["github-config"].name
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
        context        = "check"
        integration_id = local.github_actions
      }
    }
  }
}

resource "github_repository_ruleset" "delivery_main" {
  repository  = github_repository.platform["delivery"].name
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
        context        = "unit"
        integration_id = local.github_actions
      }
      required_check {
        context        = "self-test / passed"
        integration_id = local.github_actions
      }
    }
  }
}

resource "github_repository_ruleset" "unchecked_main" {
  for_each    = local.unchecked
  repository  = github_repository.platform[each.key].name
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
  }
}

# Apps name a module by its version, and an approver has seen what that version does. So a tag must never move.
resource "github_repository_ruleset" "module_versions" {
  repository  = github_repository.platform["terraform-modules"].name
  name        = "versions"
  target      = "tag"
  enforcement = "active"
  conditions {
    ref_name {
      include = ["~ALL"]
      exclude = []
    }
  }
  rules {
    deletion = true
    update   = true
  }
}

# It decides what a cluster admits, so it is reviewed apart from the workflows that sign releases.
resource "github_repository_ruleset" "clusters_main" {
  repository  = github_repository.platform["clusters"].name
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
        context        = "admission"
        integration_id = local.github_actions
      }
    }
  }
}

# App repos run the workflows on this branch.
resource "github_repository_ruleset" "delivery_stable" {
  repository  = github_repository.platform["delivery"].name
  name        = "stable"
  target      = "branch"
  enforcement = "active"
  conditions {
    ref_name {
      include = ["refs/heads/stable"]
      exclude = []
    }
  }
  rules {
    deletion         = true
    non_fast_forward = true
    required_status_checks {
      dynamic "required_check" {
        for_each = ["unit", "self-test / passed"]
        content {
          context        = required_check.value
          integration_id = local.github_actions
        }
      }
    }
  }
}

variable "open_gitops" {
  description = "Lets a person merge a pull request in gitops. Only for a short time, to change its README."
  type        = bool
  default     = false
}

# The cluster runs what this branch says, so only the promoter may change it. Not even a merged pull request may.
resource "github_repository_ruleset" "gitops_main" {
  repository  = github_repository.platform["gitops"].name
  name        = "main"
  target      = "branch"
  enforcement = "active"
  conditions {
    ref_name {
      include = local.protected_branches
      exclude = []
    }
  }
  bypass_actors {
    actor_id    = 6298382 # the App ID of poc-myci-promoter
    actor_type  = "Integration"
    bypass_mode = "always"
  }
  rules {
    deletion         = true
    non_fast_forward = true
    update           = !var.open_gitops
    pull_request { required_approving_review_count = 0 } # 1 once there is a second member
  }
}
