terraform {
  required_version = ">= 1.11"
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
  backend "s3" {
    bucket              = "poc-myci-terraform-state-035262716141"
    key                 = "github-config.tfstate"
    region              = "eu-west-2"
    allowed_account_ids = ["035262716141"]
    encrypt             = true
    use_lockfile        = true
  }
}

provider "github" {
  owner = "poc-myci" # the token comes from GITHUB_TOKEN
}
