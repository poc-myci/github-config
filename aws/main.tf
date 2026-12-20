# The signing key of the GitHub App poc-myci-promoter, and who may use it. It has a state of its own,
# so that one plan cannot change both this and the rules on GitHub.
terraform {
  required_version = ">= 1.11"
  required_providers {
    http = {
      source  = "hashicorp/http"
      version = "~> 3.5"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    bucket              = "poc-myci-terraform-state-035262716141"
    key                 = "aws.tfstate"
    region              = "eu-west-2"
    allowed_account_ids = ["035262716141"]
    encrypt             = true
    use_lockfile        = true
  }
}

provider "aws" {
  region              = "eu-west-2"
  allowed_account_ids = ["035262716141"] # never another account, whatever the credentials are for
}

locals {
  github = "token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.github}"
  client_id_list = ["sts.amazonaws.com"]
}

# Any repo of the organization, but only in a job that the platform's own workflow defines.
data "aws_iam_policy_document" "trust" {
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
      variable = "${local.github}:repository_owner_id"
      values   = ["371069402"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.github}:job_workflow_ref"
      values   = ["poc-myci/delivery/.github/workflows/release.yml@refs/heads/stable"]
    }
    # AWS requires a condition on sub. Repos from before 15 July 2026 have no IDs in it.
    condition {
      test     = "StringLike"
      variable = "${local.github}:sub"
      values   = ["repo:poc-myci@371069402/*", "repo:poc-myci/*"]
    }
  }
}

resource "aws_iam_role" "promoter" {
  name                 = "poc-myci-promoter"
  description          = "release.yml on stable signs with the key of the GitHub App poc-myci-promoter"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600 # the least that AWS allows here. The workflow asks for 15 minutes
}

# The key is made by GitHub and imported with import-key.sh, so that it never gets into the state.
resource "aws_kms_external_key" "promoter" {
  description             = "Private key of the GitHub App poc-myci-promoter"
  key_spec                = "RSA_2048"
  key_usage               = "SIGN_VERIFY"
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.key.json
  lifecycle { prevent_destroy = true }
}

resource "aws_kms_alias" "promoter" {
  name          = "alias/poc-myci-promoter"
  target_key_id = aws_kms_external_key.promoter.id
}

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "key" {
  statement {
    sid       = "AdministratorsManageTheKey"
    actions   = ["kms:CancelKeyDeletion", "kms:Create*", "kms:Delete*", "kms:Describe*", "kms:Disable*", "kms:Enable*", "kms:Get*", "kms:ImportKeyMaterial", "kms:List*", "kms:Put*", "kms:ScheduleKeyDeletion", "kms:TagResource", "kms:UntagResource", "kms:Update*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
  statement {
    sid       = "OnlyTheReleaseSigns"
    actions   = ["kms:Sign"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.promoter.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:SigningAlgorithm"
      values   = ["RSASSA_PKCS1_V1_5_SHA_256"] # what GitHub Apps use
    }
  }
}

output "key_id" { value = aws_kms_external_key.promoter.id }
output "role_arn" { value = aws_iam_role.promoter.arn }
