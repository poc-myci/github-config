terraform {
  required_version = ">= 1.11"
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
  backend "local" {} # its path is given to init, because the state stays outside this repo
}

provider "github" {
  owner = "poc-myci" # the token comes from GITHUB_TOKEN
}
