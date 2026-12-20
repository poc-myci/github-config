# What an app's own Terraform may reach: its own buckets and its own state, per environment, and never the signing key.
# The app's Terraform runs in release.yml of delivery, which allows only the platform's modules.
data "http" "registry" {
  url = "https://raw.githubusercontent.com/poc-myci/delivery/stable/apps/apps.yaml"
  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "The registry could not be read. Without it, Terraform would remove the roles of every app."
    }
  }
}

locals {
  # The ID of the repo, because an app name can contain dashes and could then match the buckets of another app.
  app_environments = merge([for a in yamldecode(data.http.registry.response_body).apps : {
    for env in a.environments : "${a.app}:${env}" => { name = "myci-${env}-${a.repositoryId}", app = a.app, environment = env, id = a.repositoryId }
    if try(a.infrastructure, false)
  }]...)
}

resource "aws_s3_bucket" "app_state" {
  bucket = "poc-myci-app-state-035262716141"
  lifecycle { prevent_destroy = true }
}

resource "aws_s3_bucket_versioning" "app_state" {
  bucket = aws_s3_bucket.app_state.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_public_access_block" "app_state" {
  bucket                  = aws_s3_bucket.app_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "app_trust" {
  for_each = local.app_environments
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github}:job_workflow_ref"
      values   = ["poc-myci/delivery/.github/workflows/release.yml@refs/heads/stable"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github}:repository_id"
      values   = [tostring(each.value.id)]
    }
    # Any branch may change dev and staging. Prod is only for what was merged into a protected branch.
    condition {
      test     = "StringLike"
      variable = "${local.github}:sub"
      values = each.value.environment == "prod" ? [
        "repo:poc-myci*:ref:refs/heads/main", "repo:poc-myci*:ref:refs/heads/release/*",
      ] : ["repo:poc-myci*:ref:refs/heads/*"]
    }
  }
}

data "aws_iam_policy_document" "app" {
  for_each = local.app_environments
  statement {
    sid       = "ItsOwnBuckets"
    actions   = ["s3:*"]
    resources = ["arn:aws:s3:::${each.value.name}-*"]
  }
  statement {
    sid       = "ItsOwnState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.app_state.arn}/${each.value.environment}/${each.value.id}.tfstate", "${aws_s3_bucket.app_state.arn}/${each.value.environment}/${each.value.id}.tfstate.tflock"]
  }
  statement {
    sid       = "FindItsState"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.app_state.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${each.value.environment}/${each.value.id}.tfstate*"]
    }
  }
}

resource "aws_iam_role" "app" {
  for_each           = local.app_environments
  name               = each.value.name
  description        = "The Terraform of ${each.value.app} in ${each.value.environment}"
  assume_role_policy = data.aws_iam_policy_document.app_trust[each.key].json
}

resource "aws_iam_role_policy" "app" {
  for_each = local.app_environments
  name     = "own-infrastructure"
  role     = aws_iam_role.app[each.key].id
  policy   = data.aws_iam_policy_document.app[each.key].json
}
